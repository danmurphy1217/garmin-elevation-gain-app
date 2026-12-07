import Toybox.Lang;
import Toybox.Math;
import Toybox.System;

(:glance, :background)
module ElevationFormat {
    const FEET_PER_METER = 3.2808399f;
    const UNIT_FEET = "ft";
    const UNIT_METERS = "m";

    (:glance, :background)
    function useStatuteUnits() as Boolean {
        var settings = System.getDeviceSettings();
        return settings.elevationUnits == System.UNIT_STATUTE;
    }

    (:glance, :background)
    function metersToDisplayValue(meters as Float, statute as Boolean) as Number {
        var safeMeters = meters < 0.0f ? 0.0f : meters;
        if (statute) {
            return Math.round(safeMeters * FEET_PER_METER).toNumber();
        }
        return Math.round(safeMeters).toNumber();
    }

    (:glance, :background)
    function formatWithCommas(value as Number) as String {
        var absVal = value < 0 ? -value : value;
        var raw = absVal.toString();
        var len = raw.length();
        if (len <= 3) {
            return value < 0 ? ("-" + raw) : raw;
        }

        var result = "";
        var firstGroup = len % 3;
        if (firstGroup == 0) {
            firstGroup = 3;
        }
        result = raw.substring(0, firstGroup) as String;
        var idx = firstGroup;
        while (idx < len) {
            result = result + "," + (raw.substring(idx, idx + 3) as String);
            idx += 3;
        }
        return value < 0 ? ("-" + result) : result;
    }

    (:glance, :background)
    function formatElevation(meters as Float, statute as Boolean) as String {
        var displayVal = metersToDisplayValue(meters, statute);
        var suffix = statute ? UNIT_FEET : UNIT_METERS;
        return formatWithCommas(displayVal) + " " + suffix;
    }

    (:glance, :background)
    function formatCompactNumber(meters as Float, statute as Boolean) as String {
        var displayVal = metersToDisplayValue(meters, statute);
        if (displayVal >= 10000) {
            var kVal = displayVal.toFloat() / 1000.0f;
            return kVal.format("%.1f") + "k";
        }
        return formatWithCommas(displayVal);
    }

    (:glance, :background)
    function formatCompactElevation(meters as Float, statute as Boolean) as String {
        var suffix = statute ? UNIT_FEET : UNIT_METERS;
        return formatCompactNumber(meters, statute) + " " + suffix;
    }

    (:glance, :background)
    function formatShortMonthDay(isoDate as String) as String {
        if (isoDate.length() < 10) {
            return isoDate;
        }
        var monthPart = isoDate.substring(5, 7) as String;
        var dayPart = isoDate.substring(8, 10) as String;
        return monthPart + "/" + dayPart;
    }
}
