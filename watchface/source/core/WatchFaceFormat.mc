import Toybox.Lang;
import Toybox.Math;
import Toybox.System;

module WatchFaceFormat {
    const METERS_PER_MILE = 1609.344f;
    const METERS_PER_KM = 1000.0f;
    const FEET_PER_METER = 3.2808399f;
    const SECONDS_PER_DAY = 86400;
    const PLACEHOLDER_VALUE = "--";

    const SUFFIX_FT = " ft";
    const SUFFIX_M = " m";
    const UNIT_FT = "FT";
    const UNIT_M = "M";
    const UNIT_MI = "MI";
    const UNIT_KM = "KM";
    const UNIT_BPM = "BPM";

    enum ThemeMode {
        THEME_DARK = 0,
        THEME_PAPER = 1,
        THEME_WHITE = 2,
    }

    enum SunEventType {
        SUN_EVENT_NONE = 0,
        SUN_EVENT_SUNRISE = 1,
        SUN_EVENT_SUNSET = 2,
    }

    enum SunDisplayMode {
        SUN_MODE_AUTO = 0,
        SUN_MODE_SUNRISE = 1,
        SUN_MODE_SUNSET = 2,
    }

    class NextSunEvent {
        public var eventType as SunEventType;
        public var eventSec as Number?;

        public function initialize(eventTypeVal as SunEventType, eventSecVal as Number?) {
            eventType = eventTypeVal;
            eventSec = eventSecVal;
        }
    }

    function useStatuteElevation() as Boolean {
        return System.getDeviceSettings().elevationUnits == System.UNIT_STATUTE;
    }

    function useStatuteDistance() as Boolean {
        return System.getDeviceSettings().distanceUnits == System.UNIT_STATUTE;
    }

    function formatHour(hour24 as Number, is24Hour as Boolean) as String {
        if (is24Hour) {
            return hour24.format("%02d");
        }
        var hour12 = hour24 % 12;
        if (hour12 == 0) {
            hour12 = 12;
        }
        return hour12.format("%d");
    }

    function formatMinute(minute as Number) as String {
        return minute.format("%02d");
    }

    function formatMeridiem(hour24 as Number, is24Hour as Boolean) as String {
        if (is24Hour) {
            return "24H";
        }
        return hour24 < 12 ? "AM" : "PM";
    }

    function formatDistanceWithUnit(meters as Float, statute as Boolean) as String {
        var safeMeters = meters < 0.0f ? 0.0f : meters;
        var divisor = statute ? METERS_PER_MILE : METERS_PER_KM;
        var val = safeMeters / divisor;
        var numStr = val >= 100.0f
            ? Math.round(val).toNumber().format("%d")
            : val.format("%.1f");
        return numStr + (statute ? UNIT_MI : UNIT_KM);
    }

    function formatElevationLedgerValue(rawText as String, statute as Boolean) as String {
        if (rawText.equals(PLACEHOLDER_VALUE)) {
            return PLACEHOLDER_VALUE;
        }
        var stripped = stripElevationUnit(rawText).toUpper();
        return stripped + (statute ? UNIT_FT : UNIT_M);
    }

    function stripElevationUnit(rawText as String) as String {
        var len = rawText.length();
        if (len > SUFFIX_FT.length()) {
            var tailFt = rawText.substring(len - SUFFIX_FT.length(), len) as String;
            if (tailFt.equals(SUFFIX_FT)) {
                return rawText.substring(0, len - SUFFIX_FT.length()) as String;
            }
        }
        if (len > SUFFIX_M.length()) {
            var tailM = rawText.substring(len - SUFFIX_M.length(), len) as String;
            if (tailM.equals(SUFFIX_M)) {
                return rawText.substring(0, len - SUFFIX_M.length()) as String;
            }
        }
        return rawText;
    }

    function formatElevationFromNumeric(meters as Float, statute as Boolean) as String {
        var safe = meters < 0.0f ? 0.0f : meters;
        var displayVal = statute
            ? Math.round(safe * FEET_PER_METER).toNumber()
            : Math.round(safe).toNumber();
        if (displayVal >= 10000) {
            var kVal = displayVal.toFloat() / 1000.0f;
            return kVal.format("%.1f") + "K";
        }
        return formatWithCommas(displayVal);
    }

    function formatWithCommas(value as Number) as String {
        var absVal = value < 0 ? -value : value;
        var raw = absVal.toString();
        var len = raw.length();
        if (len <= 3) {
            return value < 0 ? ("-" + raw) : raw;
        }
        var firstGroup = len % 3;
        if (firstGroup == 0) {
            firstGroup = 3;
        }
        var result = raw.substring(0, firstGroup) as String;
        var idx = firstGroup;
        while (idx < len) {
            result = result + "," + (raw.substring(idx, idx + 3) as String);
            idx += 3;
        }
        return value < 0 ? ("-" + result) : result;
    }

    function formatSecondsOfDayTime(secondsSinceMidnight as Number, is24Hour as Boolean) as String {
        var clamped = secondsSinceMidnight % SECONDS_PER_DAY;
        if (clamped < 0) {
            clamped += SECONDS_PER_DAY;
        }
        var hours = clamped / 3600;
        var mins = (clamped % 3600) / 60;
        return formatHour(hours, is24Hour) + ":" + formatMinute(mins);
    }

    function resolveNextSunEvent(
        nowSec as Number,
        sunriseSec as Number?,
        sunsetSec as Number?
    ) as NextSunEvent {
        if (sunriseSec != null && nowSec < (sunriseSec as Number)) {
            return new NextSunEvent(SUN_EVENT_SUNRISE, sunriseSec);
        }
        if (sunsetSec != null && nowSec < (sunsetSec as Number)) {
            return new NextSunEvent(SUN_EVENT_SUNSET, sunsetSec);
        }
        if (sunriseSec != null) {
            return new NextSunEvent(SUN_EVENT_SUNRISE, sunriseSec);
        }
        if (sunsetSec != null) {
            return new NextSunEvent(SUN_EVENT_SUNSET, sunsetSec);
        }
        return new NextSunEvent(SUN_EVENT_NONE, null);
    }

    function resolveSunEventForMode(
        mode as SunDisplayMode,
        nowSec as Number,
        sunriseSec as Number?,
        sunsetSec as Number?
    ) as NextSunEvent {
        if (mode == SUN_MODE_SUNRISE && sunriseSec != null) {
            return new NextSunEvent(SUN_EVENT_SUNRISE, sunriseSec);
        }
        if (mode == SUN_MODE_SUNSET && sunsetSec != null) {
            return new NextSunEvent(SUN_EVENT_SUNSET, sunsetSec);
        }
        return resolveNextSunEvent(nowSec, sunriseSec, sunsetSec);
    }

    function flippedSunMode(currentEventType as SunEventType) as SunDisplayMode {
        if (currentEventType == SUN_EVENT_SUNSET) {
            return SUN_MODE_SUNRISE;
        }
        return SUN_MODE_SUNSET;
    }

    // Returns 0.0..1.0 solar progression across the bottom horizon curve.
    function computeSunArcProgress(
        nowSec as Number,
        sunriseSec as Number?,
        sunsetSec as Number?
    ) as Float {
        if (sunriseSec != null && sunsetSec != null && sunsetSec > sunriseSec) {
            if (nowSec >= sunriseSec && nowSec <= sunsetSec) {
                return (nowSec - sunriseSec).toFloat() / (sunsetSec - sunriseSec).toFloat();
            }
            if (nowSec < sunriseSec) {
                return 0.08f;
            }
            return 0.92f;
        }
        // Fallback smoothly across the 24h day when sunrise/sunset is unavailable.
        var ratio = nowSec.toFloat() / SECONDS_PER_DAY.toFloat();
        if (ratio < 0.0f) {
            return 0.0f;
        }
        if (ratio > 1.0f) {
            return 1.0f;
        }
        return ratio;
    }

    // Returns 0.0..1.0 fill fraction for a single battery arc segment (e.g., 50% -> seg 2 = 0.5).
    function batterySegmentFill(pct as Number, segIndex as Number, totalSegments as Number) as Float {
        if (totalSegments <= 0) {
            return 0.0f;
        }
        var segSize = 100.0f / totalSegments.toFloat();
        var segStart = segIndex.toFloat() * segSize;
        var ratio = (pct.toFloat() - segStart) / segSize;
        if (ratio <= 0.0f) {
            return 0.0f;
        }
        if (ratio >= 1.0f) {
            return 1.0f;
        }
        return ratio;
    }

    // Garmin Gregorian day_of_week: 1=Sun, 2=Mon, 3=Tue, ..., 7=Sat.
    function secondsSinceMondayStart(
        dayOfWeekSun1 as Number,
        hour as Number,
        minute as Number,
        second as Number
    ) as Number {
        var daysSinceMonday = dayOfWeekSun1 == 1 ? 6 : (dayOfWeekSun1 - 2);
        if (daysSinceMonday < 0) {
            daysSinceMonday = 0;
        }
        return daysSinceMonday * SECONDS_PER_DAY + hour * 3600 + minute * 60 + second;
    }
}
