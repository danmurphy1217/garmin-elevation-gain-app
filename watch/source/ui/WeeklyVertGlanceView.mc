import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

(:glance)
class WeeklyVertGlanceView extends WatchUi.GlanceView {
    private var _summary as WeeklyVertModels.WeeklyVertSummaryModel? = null;

    public function initialize() {
        GlanceView.initialize();
    }

    public function onShow() as Void {
        _summary = SummaryStorage.loadSummary();
    }

    public function onUpdate(dc as Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        var width = dc.getWidth();
        var height = dc.getHeight();
        var statute = ElevationFormat.useStatuteUnits();
        var summary = _summary;

        var titleY = (height * 0.14f).toNumber();
        var valueY = (height * 0.46f).toNumber();
        var splitY = (height * 0.80f).toNumber();

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, titleY, Graphics.FONT_XTINY, "WEEKLY VERT", Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        if (summary == null) {
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(0, valueY, Graphics.FONT_SMALL, "Open to sync", Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }

        var cw = summary.currentWeek;
        var totalText = ElevationFormat.formatElevation(cw.totalM, statute);
        var outText = "Out " + ElevationFormat.formatCompactElevation(cw.outdoorM, statute);
        var inText = "In " + ElevationFormat.formatCompactElevation(cw.indoorM, statute);

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, valueY, Graphics.FONT_MEDIUM, totalText, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        var splitX = (width * 0.52f).toNumber();
        dc.setColor(Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
        dc.drawText(0, splitY, Graphics.FONT_XTINY, outText, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(Graphics.COLOR_ORANGE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(splitX, splitY, Graphics.FONT_XTINY, inText, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}
