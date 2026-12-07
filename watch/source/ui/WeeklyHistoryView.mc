import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

module WeeklyChartLayout {
    const TAP_PAD_X = 24;
    const TAP_PAD_TOP = 30;
    const TAP_PAD_BOTTOM = 44;

    // Maps a touch (x, y) on the 6-week chart (oldest on left, newest on right)
    // to a week index (0 = current week, barCount - 1 = oldest), or -1 if outside.
    function weekIndexForTap(
        x as Number,
        y as Number,
        chartLeft as Number,
        chartWidth as Number,
        chartTop as Number,
        chartBottom as Number,
        barCount as Number
    ) as Number {
        if (barCount <= 0 || chartWidth <= 0) {
            return -1;
        }
        if (y < chartTop - TAP_PAD_TOP || y > chartBottom + TAP_PAD_BOTTOM) {
            return -1;
        }
        if (x < chartLeft - TAP_PAD_X || x > chartLeft + chartWidth + TAP_PAD_X) {
            return -1;
        }

        var relX = x - chartLeft;
        if (relX < 0) {
            relX = 0;
        }
        if (relX >= chartWidth) {
            relX = chartWidth - 1;
        }

        var pos = (relX * barCount) / chartWidth;
        if (pos < 0) {
            pos = 0;
        }
        if (pos >= barCount) {
            pos = barCount - 1;
        }
        return barCount - 1 - pos;
    }
}

class WeeklyHistoryView extends WatchUi.View {
    private const MAX_BARS = 6;
    private const LABEL_OUTDOOR = "Outdoor ";
    private const LABEL_INDOOR = "Indoor ";

    private var _summary as WeeklyVertModels.WeeklyVertSummaryModel? = null;
    private var _statusText as String = "";
    private var _fetcher as WeeklyVertClient.FetchRunner? = null;
    private var _hasFetchedOnce as Boolean = false;
    private var _selectedWeekIdx as Number = 0;

    // Cached chart geometry for direct touch bar hit-testing.
    private var _chartLeft as Number = 0;
    private var _chartWidth as Number = 0;
    private var _chartTop as Number = 0;
    private var _chartBottom as Number = 0;
    private var _barCount as Number = 0;

    public function initialize() {
        View.initialize();
        _summary = SummaryStorage.loadSummary();
    }

    public function onShow() as Void {
        _summary = SummaryStorage.loadSummary();
        if (!_hasFetchedOnce) {
            _hasFetchedOnce = true;
            refreshFromWorker();
        }
    }

    public function refreshFromWorker() as Void {
        _statusText = "Syncing...";
        WatchUi.requestUpdate();
        _fetcher = new WeeklyVertClient.FetchRunner(method(:onFetchComplete));
        (_fetcher as WeeklyVertClient.FetchRunner).fetchWeeklyVert();
    }

    public function reloadFromStorage() as Void {
        _summary = SummaryStorage.loadSummary();
        WatchUi.requestUpdate();
    }

    public function onFetchComplete(
        status as WeeklyVertClient.FetchStatus,
        summary as WeeklyVertModels.WeeklyVertSummaryModel?
    ) as Void {
        if (status == WeeklyVertClient.STATUS_OK && summary != null) {
            _summary = summary;
            _statusText = "";
            ComplicationPublisher.publishSummary(summary);
            var maxIdx = getDisplayedWeekCount() - 1;
            if (maxIdx < 0) {
                _selectedWeekIdx = 0;
            } else if (_selectedWeekIdx > maxIdx) {
                _selectedWeekIdx = 0;
            }
        } else if (status == WeeklyVertClient.STATUS_NOT_CONFIGURED) {
            _statusText = "Set API URL & token";
        } else if (status == WeeklyVertClient.STATUS_UNAUTHORIZED) {
            _statusText = "Invalid API token";
        } else {
            _statusText = "Offline (cached)";
        }
        WatchUi.requestUpdate();
    }

    public function getSummary() as WeeklyVertModels.WeeklyVertSummaryModel? {
        return _summary;
    }

    public function cycleSelectedWeek() as Void {
        var count = getDisplayedWeekCount();
        if (count <= 1) {
            return;
        }
        _selectedWeekIdx = (_selectedWeekIdx + 1) % count;
        WatchUi.requestUpdate();
    }

    public function selectBarAt(x as Number, y as Number) as Boolean {
        var weekIdx = WeeklyChartLayout.weekIndexForTap(
            x,
            y,
            _chartLeft,
            _chartWidth,
            _chartTop,
            _chartBottom,
            _barCount
        );
        if (weekIdx < 0) {
            return false;
        }
        _selectedWeekIdx = weekIdx;
        WatchUi.requestUpdate();
        return true;
    }

    private function getDisplayedWeekCount() as Number {
        if (_summary == null) {
            return 0;
        }
        var total = (_summary as WeeklyVertModels.WeeklyVertSummaryModel).weeks.size();
        return total < MAX_BARS ? total : MAX_BARS;
    }

    public function onUpdate(dc as Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var statute = ElevationFormat.useStatuteUnits();

        if (_summary == null) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(
                cx,
                (h * 0.14f).toNumber(),
                Graphics.FONT_XTINY,
                "WEEKLY ELEVATION",
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
            );
            var msg = _statusText.length() > 0 ? _statusText : "No data yet";
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h / 2, Graphics.FONT_SMALL, msg, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            drawPageDots(dc, cx, h, 0);
            return;
        }

        var summary = _summary as WeeklyVertModels.WeeklyVertSummaryModel;
        var count = getDisplayedWeekCount();
        var idx = _selectedWeekIdx;
        if (idx < 0 || idx >= count) {
            idx = 0;
            _selectedWeekIdx = 0;
        }

        var selectedBucket = summary.weeks[idx];
        var headerTitle = idx == 0
            ? "THIS WEEK"
            : ("WK OF " + ElevationFormat.formatShortMonthDay(selectedBucket.startDate));

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.11f).toNumber(),
            Graphics.FONT_XTINY,
            headerTitle,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.22f).toNumber(),
            Graphics.FONT_MEDIUM,
            ElevationFormat.formatElevation(selectedBucket.totalM, statute),
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        drawSplitLegend(dc, cx, (h * 0.33f).toNumber(), selectedBucket.outdoorM, selectedBucket.indoorM, statute);
        drawWeekBars(dc, summary.weeks, w, h, statute);

        if (_statusText.length() > 0) {
            dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
            dc.drawText(
                cx,
                (h * 0.85f).toNumber(),
                Graphics.FONT_XTINY,
                _statusText,
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
            );
        }

        drawPageDots(dc, cx, h, 0);
    }

    private function drawSplitLegend(
        dc as Dc,
        cx as Number,
        y as Number,
        outdoorM as Float,
        indoorM as Float,
        statute as Boolean
    ) as Void {
        var font = Graphics.FONT_XTINY;
        var outText = LABEL_OUTDOOR + ElevationFormat.formatCompactNumber(outdoorM, statute);
        var inText = LABEL_INDOOR + ElevationFormat.formatCompactNumber(indoorM, statute);
        var outW = dc.getTextWidthInPixels(outText, font);
        var inW = dc.getTextWidthInPixels(inText, font);
        var gap = 14;
        var totalW = outW + gap + inW;
        var startX = cx - totalW / 2;

        dc.setColor(Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX, y, font, outText, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(Graphics.COLOR_ORANGE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX + outW + gap, y, font, inText, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function drawWeekBars(
        dc as Dc,
        weeks as Array<WeeklyVertModels.WeekBucketModel>,
        w as Number,
        h as Number,
        statute as Boolean
    ) as Void {
        var count = weeks.size() < MAX_BARS ? weeks.size() : MAX_BARS;
        _barCount = count;
        if (count <= 0) {
            return;
        }

        var maxM = 0.0f;
        for (var i = 0; i < count; i += 1) {
            if (weeks[i].totalM > maxM) {
                maxM = weeks[i].totalM;
            }
        }
        var scaleMaxM = maxM > 0.0f ? maxM : 1.0f;

        _chartLeft = (w * 0.14f).toNumber();
        _chartWidth = (w * 0.72f).toNumber();
        _chartTop = (h * 0.45f).toNumber();
        _chartBottom = (h * 0.75f).toNumber();
        var chartHeight = _chartBottom - _chartTop;

        // Subtle peak scale line + label at top of chart.
        if (maxM > 0.0f) {
            dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(
                _chartLeft,
                _chartTop - (h * 0.03f).toNumber(),
                Graphics.FONT_XTINY,
                ElevationFormat.formatCompactElevation(maxM, statute),
                Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER
            );
        }

        var slotW = _chartWidth / count;
        var barW = (slotW * 0.64f).toNumber();
        if (barW < 4) {
            barW = 4;
        }

        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(_chartLeft, _chartBottom, _chartLeft + _chartWidth, _chartBottom);

        // Render oldest on left -> newest (current week) on right with uniform green/orange colors.
        for (var pos = 0; pos < count; pos += 1) {
            var weekIdx = count - 1 - pos;
            var bucket = weeks[weekIdx];
            var barX = _chartLeft + pos * slotW + (slotW - barW) / 2;
            var isSelected = weekIdx == _selectedWeekIdx;

            var safeOutdoorM = bucket.outdoorM < 0.0f ? 0.0f : bucket.outdoorM;
            var safeIndoorM = bucket.indoorM < 0.0f ? 0.0f : bucket.indoorM;
            var outdoorH = ((safeOutdoorM / scaleMaxM) * chartHeight.toFloat()).toNumber();
            var indoorH = ((safeIndoorM / scaleMaxM) * chartHeight.toFloat()).toNumber();
            if (safeOutdoorM > 0.0f && outdoorH < 2) {
                outdoorH = 2;
            }
            if (safeIndoorM > 0.0f && indoorH < 2) {
                indoorH = 2;
            }
            if (outdoorH > chartHeight) {
                outdoorH = chartHeight;
            }
            if (outdoorH + indoorH > chartHeight) {
                indoorH = chartHeight - outdoorH;
            }
            if (indoorH < 0) {
                indoorH = 0;
            }

            if (outdoorH > 0) {
                dc.setColor(Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(barX, _chartBottom - outdoorH, barW, outdoorH);
            }
            if (indoorH > 0) {
                dc.setColor(Graphics.COLOR_ORANGE, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(barX, _chartBottom - outdoorH - indoorH, barW, indoorH);
            }

            var totalBarH = outdoorH + indoorH;
            if (isSelected) {
                dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                if (totalBarH > 0) {
                    dc.drawRectangle(barX - 1, _chartBottom - totalBarH - 1, barW + 2, totalBarH + 2);
                }
                dc.fillRectangle(barX, _chartBottom + 3, barW, 3);

                var label = weekIdx == 0 ? "Now" : ElevationFormat.formatShortMonthDay(bucket.startDate);
                dc.drawText(
                    barX + barW / 2,
                    _chartBottom + (h * 0.08f).toNumber(),
                    Graphics.FONT_XTINY,
                    label,
                    Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
                );
            } else {
                dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(barX + barW / 2 - 1, _chartBottom + 3, 2, 2);
            }
        }
    }

    private function drawPageDots(dc as Dc, cx as Number, h as Number, activePage as Number) as Void {
        var dotY = (h * 0.93f).toNumber();
        var spacing = 10;
        dc.setColor(activePage == 0 ? Graphics.COLOR_WHITE : Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx - spacing / 2, dotY, 3);
        dc.setColor(activePage == 1 ? Graphics.COLOR_WHITE : Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx + spacing / 2, dotY, 3);
    }
}

class WeeklyHistoryDelegate extends WatchUi.BehaviorDelegate {
    private var _view as WeeklyHistoryView;

    public function initialize(view as WeeklyHistoryView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    // Do not override onSelect(): BehaviorDelegate maps screen taps to onSelect()
    // before onTap(), which would consume touch coordinates on touchscreen watches.
    public function onTap(clickEvent as WatchUi.ClickEvent) as Boolean {
        var coords = clickEvent.getCoordinates();
        _view.selectBarAt(coords[0], coords[1]);
        return true;
    }

    public function onKey(keyEvent as WatchUi.KeyEvent) as Boolean {
        if (keyEvent.getKey() == WatchUi.KEY_ENTER) {
            _view.cycleSelectedWeek();
            return true;
        }
        return false;
    }

    public function onNextPage() as Boolean {
        var sportView = new SportBreakdownView(_view);
        WatchUi.pushView(sportView, new SportBreakdownDelegate(_view), WatchUi.SLIDE_UP);
        return true;
    }

    public function onMenu() as Boolean {
        _view.refreshFromWorker();
        return true;
    }
}
