import Toybox.Application.Properties;
import Toybox.Complications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

class AlpineElevationFaceView extends WatchUi.WatchFace {
    private const PROP_THEME_MODE = "theme_mode";
    private const PROP_SHOW_HEART_RATE = "show_heart_rate";

    private const COMP_LONG_LABEL = "Weekly Elevation";
    private const COMP_SHORT_LABEL = "ELEV";
    private const COMP_LEGACY_LONG_LABEL = "Weekly Vert";
    private const COMP_LEGACY_SHORT_LABEL = "VERT";

    private const ROW_LABEL_ELEV = "ELEV. GAIN";
    private const ROW_LABEL_DIST = "WEEKLY DIST";
    private const ROW_LABEL_HR = "HEART RATE";

    private var _timeFont as WatchUi.FontResource?;
    private var _monoFont as WatchUi.FontResource?;
    private var _smallFont as WatchUi.FontResource?;

    private var _themeMode as Number = WatchFaceFormat.THEME_DARK;
    private var _showHeartRate as Boolean = false;
    private var _elevComplicationId as Complications.Id? = null;
    private var _elevDisplayRaw as String = WatchFaceFormat.PLACEHOLDER_VALUE;
    private var _weeklyDistanceMeters as Float = 0.0f;
    private var _fallbackRunDistanceId as Complications.Id? = null;
    private var _fallbackRunDistanceMeters as Float = 0.0f;
    private var _sunriseId as Complications.Id? = null;
    private var _sunsetId as Complications.Id? = null;
    private var _sunriseSec as Number? = null;
    private var _sunsetSec as Number? = null;
    private var _sunDisplayMode as WatchFaceFormat.SunDisplayMode = WatchFaceFormat.SUN_MODE_AUTO;
    private var _lastDisplayedSunType as WatchFaceFormat.SunEventType = WatchFaceFormat.SUN_EVENT_NONE;

    private const DISTANCE_REFRESH_SEC = 900;

    private var _lastDistanceFetchEpoch as Number = 0;
    private var _screenHeight as Number = 280;

    public function initialize() {
        WatchFace.initialize();
        reloadThemeSetting();
    }

    public function onLayout(dc as Dc) as Void {
        _timeFont = WatchUi.loadResource(Rez.Fonts.AlpineTimeFont) as WatchUi.FontResource;
        _monoFont = WatchUi.loadResource(Rez.Fonts.AlpineMonoFont) as WatchUi.FontResource;
        _smallFont = WatchUi.loadResource(Rez.Fonts.AlpineSmallFont) as WatchUi.FontResource;
    }

    public function onShow() as Void {
        reloadThemeSetting();
        subscribeToComplications();
        refreshWeeklyDistance(true);
    }

    public function onHide() as Void {
        if (Toybox has :Complications) {
            try {
                Complications.unsubscribeFromAllUpdates();
                Complications.registerComplicationChangeCallback(null);
            } catch (ex) {
                // Safe no-op on exit.
            }
        }
    }

    public function reloadThemeSetting() as Void {
        try {
            var raw = Properties.getValue(PROP_THEME_MODE);
            if (raw instanceof Number && raw >= 0 && raw <= 2) {
                _themeMode = raw;
            }
        } catch (ex) {
            _themeMode = WatchFaceFormat.THEME_DARK;
        }
        try {
            var rawHr = Properties.getValue(PROP_SHOW_HEART_RATE);
            if (rawHr instanceof Boolean) {
                _showHeartRate = rawHr;
            }
        } catch (ex) {
            _showHeartRate = false;
        }
    }

    public function onComplicationChanged(id as Complications.Id) as Void {
        if (!(Toybox has :Complications)) {
            return;
        }
        try {
            var comp = Complications.getComplication(id);
            if (_elevComplicationId != null && id.equals(_elevComplicationId)) {
                updateElevationFromComplication(comp);
                WatchUi.requestUpdate();
            } else if (_fallbackRunDistanceId != null && id.equals(_fallbackRunDistanceId)) {
                updateFallbackDistanceFromComplication(comp);
                WatchUi.requestUpdate();
            } else if (_sunriseId != null && id.equals(_sunriseId)) {
                updateSunTimeFromComplication(comp, true);
                WatchUi.requestUpdate();
            } else if (_sunsetId != null && id.equals(_sunsetId)) {
                updateSunTimeFromComplication(comp, false);
                WatchUi.requestUpdate();
            }
        } catch (ex) {
            // Safe no-op if complication becomes unavailable.
        }
    }

    public function getElevationComplicationId() as Complications.Id? {
        return _elevComplicationId;
    }

    public function isElevationPressTarget(y as Number) as Boolean {
        return y >= (_screenHeight * 0.45f).toNumber() && y <= (_screenHeight * 0.58f).toNumber();
    }

    public function isSunPressTarget(y as Number) as Boolean {
        return y >= (_screenHeight * 0.72f).toNumber();
    }

    public function toggleSunDisplay() as Void {
        _sunDisplayMode = WatchFaceFormat.flippedSunMode(_lastDisplayedSunType);
        WatchUi.requestUpdate();
    }

    private function subscribeToComplications() as Void {
        if (!(Toybox has :Complications)) {
            return;
        }
        try {
            Complications.registerComplicationChangeCallback(method(:onComplicationChanged));
            var iter = Complications.getComplications();
            var comp = iter.next();
            while (comp != null) {
                var id = comp.complicationId;
                if (id != null) {
                    var cType = comp.getType();
                    if (isWeeklyElevationComplication(comp)) {
                        _elevComplicationId = id;
                        Complications.subscribeToUpdates(id);
                        updateElevationFromComplication(comp);
                    } else if (cType == Complications.COMPLICATION_TYPE_WEEKLY_RUN_DISTANCE) {
                        _fallbackRunDistanceId = id;
                        Complications.subscribeToUpdates(id);
                        updateFallbackDistanceFromComplication(comp);
                    } else if (cType == Complications.COMPLICATION_TYPE_SUNRISE) {
                        _sunriseId = id;
                        Complications.subscribeToUpdates(id);
                        updateSunTimeFromComplication(comp, true);
                    } else if (cType == Complications.COMPLICATION_TYPE_SUNSET) {
                        _sunsetId = id;
                        Complications.subscribeToUpdates(id);
                        updateSunTimeFromComplication(comp, false);
                    }
                }
                comp = iter.next();
            }
        } catch (ex) {
            // Safe no-op if complications service is unavailable.
        }
    }

    private function isWeeklyElevationComplication(comp as Complications.Complication) as Boolean {
        var longLabel = comp.longLabel;
        if (longLabel != null && (longLabel.equals(COMP_LONG_LABEL) || longLabel.equals(COMP_LEGACY_LONG_LABEL))) {
            return true;
        }
        var shortLabel = comp.shortLabel;
        if (shortLabel != null && (shortLabel.equals(COMP_SHORT_LABEL) || shortLabel.equals(COMP_LEGACY_SHORT_LABEL))) {
            return true;
        }
        return false;
    }

    private function updateElevationFromComplication(comp as Complications.Complication) as Void {
        var val = comp.value;
        if (val == null) {
            return;
        }
        if (val instanceof String) {
            var trimmed = WatchFaceFormat.stripElevationUnit(val);
            if (trimmed.length() > 0) {
                _elevDisplayRaw = trimmed;
            }
        } else if (val instanceof Number) {
            _elevDisplayRaw = WatchFaceFormat.formatElevationFromNumeric(
                val.toFloat(),
                WatchFaceFormat.useStatuteElevation()
            );
        } else if (val instanceof Float) {
            _elevDisplayRaw = WatchFaceFormat.formatElevationFromNumeric(
                val,
                WatchFaceFormat.useStatuteElevation()
            );
        } else if (val instanceof Double) {
            _elevDisplayRaw = WatchFaceFormat.formatElevationFromNumeric(
                val.toFloat(),
                WatchFaceFormat.useStatuteElevation()
            );
        }
    }

    private function updateFallbackDistanceFromComplication(comp as Complications.Complication) as Void {
        var val = comp.value;
        if (val instanceof Number) {
            _fallbackRunDistanceMeters = val.toFloat();
        } else if (val instanceof Float) {
            _fallbackRunDistanceMeters = val;
        } else if (val instanceof Double) {
            _fallbackRunDistanceMeters = val.toFloat();
        }
    }

    private function updateSunTimeFromComplication(comp as Complications.Complication, isSunrise as Boolean) as Void {
        var val = comp.value;
        if (val instanceof Number) {
            if (isSunrise) {
                _sunriseSec = val;
            } else {
                _sunsetSec = val;
            }
        }
    }

    private function refreshWeeklyDistance(force as Boolean) as Void {
        var nowEpoch = Time.now().value();
        if (!force && _lastDistanceFetchEpoch > 0 && (nowEpoch - _lastDistanceFetchEpoch) < DISTANCE_REFRESH_SEC) {
            return;
        }
        _lastDistanceFetchEpoch = nowEpoch;
        _weeklyDistanceMeters = WeeklyDistanceProvider.computeCurrentWeekDistanceMeters();
    }

    private function getBgColor() as Number {
        if (_themeMode == WatchFaceFormat.THEME_PAPER) {
            return Graphics.COLOR_LT_GRAY;
        }
        if (_themeMode == WatchFaceFormat.THEME_WHITE) {
            return Graphics.COLOR_WHITE;
        }
        return Graphics.COLOR_BLACK;
    }

    private function getFgColor() as Number {
        if (_themeMode == WatchFaceFormat.THEME_DARK) {
            return Graphics.COLOR_WHITE;
        }
        return Graphics.COLOR_BLACK;
    }

    private function getMutedColor() as Number {
        if (_themeMode == WatchFaceFormat.THEME_DARK) {
            return Graphics.COLOR_DK_GRAY;
        }
        return Graphics.COLOR_DK_GRAY;
    }

    private function getSubtleInkColor() as Number {
        if (_themeMode == WatchFaceFormat.THEME_DARK) {
            return Graphics.COLOR_LT_GRAY;
        }
        return Graphics.COLOR_DK_GRAY;
    }

    private function getHalftoneColor() as Number {
        if (_themeMode == WatchFaceFormat.THEME_DARK) {
            return Graphics.COLOR_LT_GRAY;
        }
        return Graphics.COLOR_DK_GRAY;
    }

    public function onUpdate(dc as Dc) as Void {
        var bg = getBgColor();
        var fg = getFgColor();
        dc.setColor(fg, bg);
        dc.clear();

        var w = dc.getWidth();
        var h = dc.getHeight();
        _screenHeight = h;

        refreshWeeklyDistance(false);
        if (_elevComplicationId == null) {
            subscribeToComplications();
        }

        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }
        drawTopBatteryArc(dc, w, h, fg);
        drawDateAndHeroTime(dc, w, h, fg);
        drawLedgerRows(dc, w, h, fg);
        drawHalftoneHorizon(dc, w, h, bg, fg);
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(false);
        }
    }

    private function drawTopBatteryArc(dc as Dc, w as Number, h as Number, fg as Number) as Void {
        var cx = w / 2;
        var cy = h / 2;
        var r = (w * 0.452f).toNumber();
        var pct = LiveStatsProvider.getBatteryPercent();

        // Single smooth mirror-symmetric battery arc (132 deg clockwise to 48 deg, centered on 90 deg).
        // Using the exact same pen width for both background track and foreground fill eliminates
        // short-segment MIP arc-cap artifacts at every battery percentage.
        var penW = (w * 0.015f).toNumber();
        if (penW < 4) {
            penW = 4;
        }
        var startDeg = 132;
        var endDeg = 48;
        var totalSpan = startDeg - endDeg;
        var fillDeg = WatchFaceFormat.computeBatteryFillDegrees(pct, totalSpan);

        dc.setPenWidth(penW);
        dc.setColor(getMutedColor(), Graphics.COLOR_TRANSPARENT);
        dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, startDeg, endDeg);

        if (fillDeg > 0) {
            dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, startDeg, startDeg - fillDeg);
        }
        dc.setPenWidth(1);

        // Tiny lightning bolt + battery percentage centered beneath the arc.
        var font = _smallFont != null ? (_smallFont as WatchUi.FontResource) : Graphics.FONT_XTINY;
        var pctStr = pct.toString();
        var textW = dc.getTextWidthInPixels(pctStr, font);
        var boltW = (w * 0.032f).toNumber();
        var boltHalfH = (h * 0.022f).toNumber();
        var boltMid = (h * 0.004f).toNumber();
        if (boltMid < 1) {
            boltMid = 1;
        }
        var gap = (w * 0.014f).toNumber();
        if (gap < 3) {
            gap = 3;
        }
        var totalW = boltW + gap + textW;
        var bx = cx - totalW / 2;
        var by = (h * 0.125f).toNumber();

        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([
            [bx + boltW / 2 + 1, by - boltHalfH],
            [bx, by + boltMid],
            [bx + boltW / 2, by + boltMid],
            [bx + boltW / 2 - 2, by + boltHalfH],
            [bx + boltW, by - boltMid],
            [bx + boltW / 2, by - boltMid],
        ]);
        dc.drawText(
            bx + boltW + gap,
            by,
            font,
            pctStr,
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER
        );
    }

    private function drawDateAndHeroTime(dc as Dc, w as Number, h as Number, fg as Number) as Void {
        var leftX = (w * 0.135f).toNumber();

        var monoFont = _monoFont != null ? (_monoFont as WatchUi.FontResource) : Graphics.FONT_XTINY;
        var smallFont = _smallFont != null ? (_smallFont as WatchUi.FontResource) : Graphics.FONT_XTINY;
        var timeFont = _timeFont != null ? (_timeFont as WatchUi.FontResource) : Graphics.FONT_NUMBER_HOT;

        // Date: e.g. "MON. 07 DEC"
        var nowInfo = Gregorian.info(Time.now(), Time.FORMAT_MEDIUM);
        var dow = nowInfo.day_of_week instanceof String
            ? (nowInfo.day_of_week as String).toUpper()
            : "";
        var mon = nowInfo.month instanceof String
            ? (nowInfo.month as String).toUpper()
            : "";
        var dateText = dow + ". " + nowInfo.day.format("%02d") + " " + mon;

        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            leftX,
            (h * 0.228f).toNumber(),
            monoFont,
            dateText,
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER
        );

        // Chunky Swiss Grotesk hero time (left-aligned editorial anchor)
        var clock = System.getClockTime();
        var is24Hour = System.getDeviceSettings().is24Hour;
        var timeStr = WatchFaceFormat.formatHour(clock.hour, is24Hour) + ":" +
            WatchFaceFormat.formatMinute(clock.min);

        var timeY = (h * 0.352f).toNumber();
        var timeX = leftX;
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            timeX,
            timeY,
            timeFont,
            timeStr,
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER
        );

        // Tuck AM/PM tightly beside the time, flush with the time's bottom baseline (omit in 24-hour mode).
        var meridiem = WatchFaceFormat.formatMeridiem(clock.hour, is24Hour);
        if (meridiem.length() > 0) {
            var timeW = dc.getTextWidthInPixels(timeStr, timeFont);
            var timeH = dc.getFontHeight(timeFont);
            var smallH = dc.getFontHeight(smallFont);
            var stampGap = (w * 0.024f).toNumber();
            var stampY = timeY + (timeH - smallH) / 2;
            dc.setColor(getSubtleInkColor(), Graphics.COLOR_TRANSPARENT);
            dc.drawText(
                timeX + timeW + stampGap,
                stampY,
                smallFont,
                meridiem,
                Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER
            );
        }
    }

    private function drawLedgerRows(dc as Dc, w as Number, h as Number, fg as Number) as Void {
        var leftX = (w * 0.135f).toNumber();
        var rightX = (w * 0.865f).toNumber();
        var monoFont = _monoFont != null ? (_monoFont as WatchUi.FontResource) : Graphics.FONT_XTINY;

        var statuteElev = WatchFaceFormat.useStatuteElevation();
        var statuteDist = WatchFaceFormat.useStatuteDistance();

        var elevValue = WatchFaceFormat.formatElevationLedgerValue(_elevDisplayRaw, statuteElev);
        var distMeters = _weeklyDistanceMeters > 0.0f
            ? _weeklyDistanceMeters
            : _fallbackRunDistanceMeters;
        var distValue = WatchFaceFormat.formatDistanceWithUnit(distMeters, statuteDist);

        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        if (_showHeartRate) {
            var hr = LiveStatsProvider.getCurrentHeartRate();
            var hrValue = hr != null
                ? (hr.toString() + WatchFaceFormat.UNIT_BPM)
                : WatchFaceFormat.PLACEHOLDER_VALUE;
            var rowStart3 = (h * 0.495f).toNumber();
            var rowStep3 = (h * 0.086f).toNumber();
            drawLedgerRow(dc, monoFont, leftX, rightX, rowStart3, ROW_LABEL_ELEV, elevValue);
            drawLedgerRow(dc, monoFont, leftX, rightX, rowStart3 + rowStep3, ROW_LABEL_DIST, distValue);
            drawLedgerRow(dc, monoFont, leftX, rightX, rowStart3 + rowStep3 * 2, ROW_LABEL_HR, hrValue);
        } else {
            var rowStart2 = (h * 0.525f).toNumber();
            var rowStep2 = (h * 0.105f).toNumber();
            drawLedgerRow(dc, monoFont, leftX, rightX, rowStart2, ROW_LABEL_ELEV, elevValue);
            drawLedgerRow(dc, monoFont, leftX, rightX, rowStart2 + rowStep2, ROW_LABEL_DIST, distValue);
        }
    }

    private function drawLedgerRow(
        dc as Dc,
        font as WatchUi.FontResource or Graphics.FontDefinition,
        leftX as Number,
        rightX as Number,
        y as Number,
        label as String,
        value as String
    ) as Void {
        dc.drawText(leftX, y, font, label, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.drawText(rightX, y, font, value, Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function drawHalftoneHorizon(
        dc as Dc,
        w as Number,
        h as Number,
        bg as Number,
        fg as Number
    ) as Void {
        var cx = w / 2;
        var cy = h / 2;
        var radius = (w < h ? w : h) / 2 - 4;
        var r2 = radius * radius;

        // Smooth alpine/solar horizon curve kept cleanly inside the circular bezel.
        var curveLeft = (w * 0.21f).toNumber();
        var curveRight = (w * 0.79f).toNumber();
        var curveSpan = curveRight - curveLeft;
        var curveBaseY = (h * 0.895f).toNumber();
        var curveAmp = (h * 0.075f).toNumber();
        var curveTopY = curveBaseY - curveAmp;
        var curvePen = w >= 380 ? 3 : 2;

        // Crisp high-visibility editorial halftone dot matrix strictly BELOW the solar horizon curve
        // (keeps Sunrise/Sunset time and icon 100% clean in solid sky above the curve).
        var dotStep = w >= 380 ? 7 : 5;
        var dotSize = w >= 380 ? 3 : 2;
        var dotClearance = curvePen + 2;

        if (dc has :setAntiAlias) {
            dc.setAntiAlias(false);
        }
        dc.setColor(getHalftoneColor(), Graphics.COLOR_TRANSPARENT);
        var y = curveTopY;
        while (y < h - 4) {
            var dy = y - cy;
            var dy2 = dy * dy;
            if (dy2 < r2) {
                var halfChord = Math.sqrt((r2 - dy2).toFloat()).toNumber();
                var xStart = cx - halfChord;
                xStart = xStart - (xStart % dotStep);
                var xEnd = cx + halfChord;
                var x = xStart;
                while (x <= xEnd) {
                    var dx = x - cx;
                    if (dx * dx + dy2 <= r2) {
                        var horizonYAtX = curveBaseY;
                        if (x >= curveLeft && x <= curveRight && curveSpan > 0) {
                            var tx = (x - curveLeft).toFloat() / curveSpan.toFloat();
                            horizonYAtX = curveBaseY - (Math.sin(tx * Math.PI) * curveAmp.toFloat()).toNumber();
                        }
                        if (y >= horizonYAtX + dotClearance) {
                            dc.fillRectangle(x, y, dotSize, dotSize);
                        }
                    }
                    x += dotStep;
                }
            }
            y += dotStep;
        }

        // Next Sunrise / Sunset readout sitting cleanly in the solid sky above the solar curve.
        var clock = System.getClockTime();
        var nowSec = clock.hour * 3600 + clock.min * 60 + clock.sec;
        var is24Hour = System.getDeviceSettings().is24Hour;
        var nextSun = WatchFaceFormat.resolveSunEventForMode(_sunDisplayMode, nowSec, _sunriseSec, _sunsetSec);
        _lastDisplayedSunType = nextSun.eventType;
        var nextSunText = nextSun.eventSec != null
            ? WatchFaceFormat.formatSecondsOfDayTime(nextSun.eventSec as Number, is24Hour)
            : WatchFaceFormat.PLACEHOLDER_VALUE;

        var monoFont = _monoFont != null ? (_monoFont as WatchUi.FontResource) : Graphics.FONT_XTINY;
        var sunTextW = dc.getTextWidthInPixels(nextSunText, monoFont);
        var iconW = (w * 0.068f).toNumber();
        var gap = (w * 0.022f).toNumber();
        var sunY = (h * 0.752f).toNumber();
        var iconPen = w >= 380 ? 2 : 1;

        // Crisp sun-over-horizon glyph aligned flush with the exact cap-top and baseline of sun time.
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }
        var textH = dc.getFontHeight(monoFont);
        var textHalfH = textH / 2;
        var iconCx = cx - (iconW + gap + sunTextW) / 2 + iconW / 2;
        var horizonY = sunY + textHalfH - 1;
        var sunR = (iconW * 0.27f).toNumber();
        if (sunR < 4) {
            sunR = 4;
        }
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(iconPen);
        dc.drawLine(iconCx - iconW / 2, horizonY, iconCx + iconW / 2, horizonY);
        dc.drawArc(iconCx, horizonY, sunR, Graphics.ARC_COUNTER_CLOCKWISE, 0, 180);

        var arrowGap = 2;
        var arrowBaseY = horizonY - sunR - arrowGap;
        var arrowTopY = sunY - textHalfH + 1;
        if (arrowTopY > arrowBaseY - 4) {
            arrowTopY = arrowBaseY - 4;
        }
        var arrowWing = (w * 0.011f).toNumber();
        if (arrowWing < 3) {
            arrowWing = 3;
        }
        if (nextSun.eventType == WatchFaceFormat.SUN_EVENT_SUNSET) {
            // Downward arrow above sun dome for sunset
            dc.drawLine(iconCx, arrowTopY, iconCx, arrowBaseY);
            dc.drawLine(iconCx - arrowWing, arrowBaseY - arrowWing, iconCx, arrowBaseY);
            dc.drawLine(iconCx + arrowWing, arrowBaseY - arrowWing, iconCx, arrowBaseY);
        } else {
            // Upward arrow above sun dome for sunrise
            dc.drawLine(iconCx, arrowTopY, iconCx, arrowBaseY);
            dc.drawLine(iconCx - arrowWing, arrowTopY + arrowWing, iconCx, arrowTopY);
            dc.drawLine(iconCx + arrowWing, arrowTopY + arrowWing, iconCx, arrowTopY);
        }
        dc.setPenWidth(1);

        dc.drawText(
            iconCx + iconW / 2 + gap,
            sunY,
            monoFont,
            nextSunText,
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER
        );

        var steps = 28;
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(curvePen);
        var prevX = curveLeft;
        var prevY = curveBaseY;
        for (var s = 1; s <= steps; s += 1) {
            var t = s.toFloat() / steps.toFloat();
            var px = curveLeft + (t * curveSpan.toFloat()).toNumber();
            var py = curveBaseY - (Math.sin(t * Math.PI) * curveAmp.toFloat()).toNumber();
            dc.drawLine(prevX, prevY, px, py);
            prevX = px;
            prevY = py;
        }
        dc.setPenWidth(1);

        // Dynamic crisp ring marker (concentric filled circles avoid MIP arc-pixel gaps).
        var prog = WatchFaceFormat.computeSunArcProgress(nowSec, _sunriseSec, _sunsetSec);
        var markX = curveLeft + (prog * curveSpan.toFloat()).toNumber();
        var markY = curveBaseY - (Math.sin(prog * Math.PI) * curveAmp.toFloat()).toNumber();
        var outerR = (w * 0.018f).toNumber();
        if (outerR < 5) {
            outerR = 5;
        }
        var innerR = outerR - (w >= 380 ? 3 : 2);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(markX, markY, outerR);
        dc.setColor(bg, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(markX, markY, innerR);
    }
}

class AlpineElevationFaceDelegate extends WatchUi.WatchFaceDelegate {
    private var _view as AlpineElevationFaceView;

    public function initialize(view as AlpineElevationFaceView) {
        WatchFaceDelegate.initialize();
        _view = view;
    }

    public function onPress(clickEvent as WatchUi.ClickEvent) as Boolean {
        var coords = clickEvent.getCoordinates();
        var tapY = coords[1];
        if (_view.isSunPressTarget(tapY)) {
            _view.toggleSunDisplay();
            return true;
        }
        if (!(Toybox has :Complications)) {
            return false;
        }
        var compId = _view.getElevationComplicationId();
        if (compId != null && _view.isElevationPressTarget(tapY)) {
            try {
                Complications.exitTo(compId);
                return true;
            } catch (ex) {
                return false;
            }
        }
        return false;
    }
}
