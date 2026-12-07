import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

(:glance)
class WeeklyVertGlanceView extends WatchUi.GlanceView {
    private const TITLE_LONG = "WEEKLY ELEVATION";
    private const TITLE_SHORT = "WEEKLY ELEV";
    private const LABEL_OUTDOOR = "Outdoor ";
    private const LABEL_INDOOR = "Indoor ";
    private const LABEL_OUTDOOR_SHORT = "Out ";
    private const LABEL_INDOOR_SHORT = "In ";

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

        var leftX = (width * 0.03f).toNumber();
        var titleFont = Graphics.FONT_GLANCE;
        var titleH = dc.getFontHeight(titleFont);
        var titleText = dc.getTextWidthInPixels(TITLE_LONG, titleFont) <= (width - leftX)
            ? TITLE_LONG
            : TITLE_SHORT;

        if (summary == null) {
            var emptyFont = Graphics.FONT_SMALL;
            var emptyH = dc.getFontHeight(emptyFont);
            var totalEmptyH = titleH + emptyH;
            if (totalEmptyH > height) {
                emptyFont = Graphics.FONT_XTINY;
                emptyH = dc.getFontHeight(emptyFont);
                totalEmptyH = titleH + emptyH;
            }
            var topY = (height - totalEmptyH) / 2;
            if (topY < 0) {
                topY = 0;
            }
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(leftX, topY, titleFont, titleText, Graphics.TEXT_JUSTIFY_LEFT);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(leftX, topY + titleH, emptyFont, "Open to sync", Graphics.TEXT_JUSTIFY_LEFT);
            return;
        }

        var splitFont = Graphics.FONT_XTINY;
        var splitH = dc.getFontHeight(splitFont);
        var valueFont = Graphics.FONT_SMALL;
        var valueH = dc.getFontHeight(valueFont);
        if (titleH + valueH + splitH > height) {
            valueFont = Graphics.FONT_GLANCE;
            valueH = dc.getFontHeight(valueFont);
        }

        var totalBlockH = titleH + valueH + splitH;
        var startY = (height - totalBlockH) / 2;
        if (startY < 0) {
            startY = 0;
        }

        var cw = summary.currentWeek;
        var totalText = ElevationFormat.formatElevation(cw.totalM, statute);
        var outNum = ElevationFormat.formatCompactNumber(cw.outdoorM, statute);
        var inNum = ElevationFormat.formatCompactNumber(cw.indoorM, statute);
        var outText = LABEL_OUTDOOR + outNum;
        var inText = LABEL_INDOOR + inNum;

        var gap = (width * 0.05f).toNumber();
        var outW = dc.getTextWidthInPixels(outText, splitFont);
        var inW = dc.getTextWidthInPixels(inText, splitFont);
        if (leftX + outW + gap + inW > width) {
            outText = LABEL_OUTDOOR_SHORT + outNum;
            inText = LABEL_INDOOR_SHORT + inNum;
            outW = dc.getTextWidthInPixels(outText, splitFont);
        }

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(leftX, startY, titleFont, titleText, Graphics.TEXT_JUSTIFY_LEFT);

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(leftX, startY + titleH, valueFont, totalText, Graphics.TEXT_JUSTIFY_LEFT);

        var splitY = startY + titleH + valueH;
        var splitX = leftX + outW + gap;
        dc.setColor(Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
        dc.drawText(leftX, splitY, splitFont, outText, Graphics.TEXT_JUSTIFY_LEFT);

        dc.setColor(Graphics.COLOR_ORANGE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(splitX, splitY, splitFont, inText, Graphics.TEXT_JUSTIFY_LEFT);
    }
}
