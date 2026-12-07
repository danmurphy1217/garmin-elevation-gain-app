import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

class SportBreakdownView extends WatchUi.View {
    private const MAX_ROWS = 4;
    private var _historyView as WeeklyHistoryView;

    public function initialize(historyView as WeeklyHistoryView) {
        View.initialize();
        _historyView = historyView;
    }

    public function onUpdate(dc as Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var statute = ElevationFormat.useStatuteUnits();
        var summary = _historyView.getSummary();

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.12f).toNumber(),
            Graphics.FONT_XTINY,
            "BY SPORT",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        if (summary == null) {
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h / 2, Graphics.FONT_SMALL, "No data", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            drawPageDots(dc, cx, h);
            return;
        }

        var cw = summary.currentWeek;
        var rangeText = ElevationFormat.formatShortMonthDay(cw.startDate) + " - " +
            ElevationFormat.formatShortMonthDay(cw.endDate);
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.21f).toNumber(),
            Graphics.FONT_XTINY,
            rangeText,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        var sports = cw.bySport;
        if (sports.size() == 0) {
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(
                cx,
                h / 2,
                Graphics.FONT_SMALL,
                "No vert this week",
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
            );
        } else {
            var rows = sports.size() < MAX_ROWS ? sports.size() : MAX_ROWS;
            var leftX = (w * 0.14f).toNumber();
            var rightX = (w * 0.86f).toNumber();
            var startY = (h * 0.34f).toNumber();
            var stepY = (h * 0.13f).toNumber();

            for (var i = 0; i < rows; i += 1) {
                var item = sports[i];
                var y = startY + i * stepY;

                dc.setColor(item.isIndoor ? Graphics.COLOR_ORANGE : Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(leftX, y, 3);

                dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                dc.drawText(
                    leftX + 10,
                    y,
                    Graphics.FONT_XTINY,
                    item.label,
                    Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER
                );

                dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
                dc.drawText(
                    rightX,
                    y,
                    Graphics.FONT_XTINY,
                    ElevationFormat.formatCompactElevation(item.ascentM, statute),
                    Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER
                );
            }
        }

        var syncedLabel = "Sync " + ElevationFormat.formatShortMonthDay(summary.generatedAt);
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.85f).toNumber(),
            Graphics.FONT_XTINY,
            syncedLabel,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );
        drawPageDots(dc, cx, h);
    }

    private function drawPageDots(dc as Dc, cx as Number, h as Number) as Void {
        var dotY = (h * 0.93f).toNumber();
        var spacing = 10;
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx - spacing / 2, dotY, 3);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx + spacing / 2, dotY, 3);
    }
}

class SportBreakdownDelegate extends WatchUi.BehaviorDelegate {
    private var _historyView as WeeklyHistoryView;

    public function initialize(historyView as WeeklyHistoryView) {
        BehaviorDelegate.initialize();
        _historyView = historyView;
    }

    public function onPreviousPage() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }

    public function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }

    public function onMenu() as Boolean {
        _historyView.refreshFromWorker();
        WatchUi.requestUpdate();
        return true;
    }
}
