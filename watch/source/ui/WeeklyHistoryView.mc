import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

class WeeklyHistoryView extends WatchUi.View {
    private const MAX_BARS = 6;
    private var _summary as WeeklyVertModels.WeeklyVertSummaryModel? = null;
    private var _statusText as String = "";
    private var _fetcher as WeeklyVertClient.FetchRunner? = null;
    private var _hasFetchedOnce as Boolean = false;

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

    public function onFetchComplete(
        status as WeeklyVertClient.FetchStatus,
        summary as WeeklyVertModels.WeeklyVertSummaryModel?
    ) as Void {
        if (status == WeeklyVertClient.STATUS_OK && summary != null) {
            _summary = summary;
            _statusText = "";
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

    public function onUpdate(dc as Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var statute = ElevationFormat.useStatuteUnits();

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.11f).toNumber(),
            Graphics.FONT_XTINY,
            "WEEKLY VERT",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        if (_summary == null) {
            var msg = _statusText.length() > 0 ? _statusText : "No data yet";
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h / 2, Graphics.FONT_SMALL, msg, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            drawFooter(dc, cx, h);
            return;
        }

        var summary = _summary as WeeklyVertModels.WeeklyVertSummaryModel;
        var cw = summary.currentWeek;

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.22f).toNumber(),
            Graphics.FONT_MEDIUM,
            ElevationFormat.formatElevation(cw.totalM, statute),
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        var splitLine = "Out " + ElevationFormat.formatCompactElevation(cw.outdoorM, statute) +
            "  In " + ElevationFormat.formatCompactElevation(cw.indoorM, statute);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.33f).toNumber(),
            Graphics.FONT_XTINY,
            splitLine,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        drawWeekBars(dc, summary.weeks, w, h);

        if (_statusText.length() > 0) {
            dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
            dc.drawText(
                cx,
                (h * 0.80f).toNumber(),
                Graphics.FONT_XTINY,
                _statusText,
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
            );
        }

        drawFooter(dc, cx, h);
    }

    private function drawWeekBars(
        dc as Dc,
        weeks as Array<WeeklyVertModels.WeekBucketModel>,
        w as Number,
        h as Number
    ) as Void {
        var count = weeks.size() < MAX_BARS ? weeks.size() : MAX_BARS;
        if (count <= 0) {
            return;
        }

        var maxM = 1.0f;
        for (var i = 0; i < count; i += 1) {
            if (weeks[i].totalM > maxM) {
                maxM = weeks[i].totalM;
            }
        }

        var chartLeft = (w * 0.16f).toNumber();
        var chartWidth = (w * 0.68f).toNumber();
        var chartTop = (h * 0.41f).toNumber();
        var chartBottom = (h * 0.72f).toNumber();
        var chartHeight = chartBottom - chartTop;

        var slotW = chartWidth / count;
        var barW = (slotW * 0.66f).toNumber();
        if (barW < 4) {
            barW = 4;
        }

        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(chartLeft, chartBottom, chartLeft + chartWidth, chartBottom);

        // Render oldest on left -> newest (current week) on right.
        for (var pos = 0; pos < count; pos += 1) {
            var weekIdx = count - 1 - pos;
            var bucket = weeks[weekIdx];
            var barX = chartLeft + pos * slotW + (slotW - barW) / 2;

            var safeOutdoorM = bucket.outdoorM < 0.0f ? 0.0f : bucket.outdoorM;
            var safeIndoorM = bucket.indoorM < 0.0f ? 0.0f : bucket.indoorM;
            var outdoorH = ((safeOutdoorM / maxM) * chartHeight.toFloat()).toNumber();
            var indoorH = ((safeIndoorM / maxM) * chartHeight.toFloat()).toNumber();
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
                dc.setColor(weekIdx == 0 ? Graphics.COLOR_GREEN : Graphics.COLOR_DK_GREEN, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(barX, chartBottom - outdoorH, barW, outdoorH);
            }
            if (indoorH > 0) {
                dc.setColor(weekIdx == 0 ? Graphics.COLOR_ORANGE : Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(barX, chartBottom - outdoorH - indoorH, barW, indoorH);
            }

            if (weekIdx == 0) {
                dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                dc.drawText(
                    barX + barW / 2,
                    chartBottom + (h * 0.04f).toNumber(),
                    Graphics.FONT_XTINY,
                    "W",
                    Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
                );
            }
        }
    }

    private function drawFooter(dc as Dc, cx as Number, h as Number) as Void {
        dc.setColor(Graphics.COLOR_BLUE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.90f).toNumber(),
            Graphics.FONT_XTINY,
            "START: Stair",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );
    }
}

class WeeklyHistoryDelegate extends WatchUi.BehaviorDelegate {
    private var _view as WeeklyHistoryView;

    public function initialize(view as WeeklyHistoryView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    public function onSelect() as Boolean {
        var recorderView = new StairRecorderView();
        WatchUi.pushView(recorderView, new StairRecorderDelegate(recorderView), WatchUi.SLIDE_LEFT);
        return true;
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
