import Toybox.Lang;
import Toybox.Math;
import Toybox.System;

(:glance)
module ElevationFormat {
    const METERS_PER_FLOOR = 3.048f;
    const FEET_PER_METER = 3.2808399f;
    const UNIT_FEET = "ft";
    const UNIT_METERS = "m";

    (:glance)
    function useStatuteUnits() as Boolean {
        var settings = System.getDeviceSettings();
        return settings.elevationUnits == System.UNIT_STATUTE;
    }

    (:glance)
    function floorsToMeters(floors as Number) as Float {
        if (floors <= 0) {
            return 0.0f;
        }
        return floors.toFloat() * METERS_PER_FLOOR;
    }

    (:glance)
    function stepsToEstimatedFloors(steps as Number, stepHeightCm as Number) as Number {
        if (steps <= 0 || stepHeightCm <= 0) {
            return 0;
        }
        var meters = steps.toFloat() * (stepHeightCm.toFloat() / 100.0f);
        return Math.round(meters / METERS_PER_FLOOR).toNumber();
    }

    (:glance)
    function metersToDisplayValue(meters as Float, statute as Boolean) as Number {
        var safeMeters = meters < 0.0f ? 0.0f : meters;
        if (statute) {
            return Math.round(safeMeters * FEET_PER_METER).toNumber();
        }
        return Math.round(safeMeters).toNumber();
    }

    (:glance)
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

    (:glance)
    function formatElevation(meters as Float, statute as Boolean) as String {
        var displayVal = metersToDisplayValue(meters, statute);
        var suffix = statute ? UNIT_FEET : UNIT_METERS;
        return formatWithCommas(displayVal) + " " + suffix;
    }

    (:glance)
    function formatCompactElevation(meters as Float, statute as Boolean) as String {
        var displayVal = metersToDisplayValue(meters, statute);
        var suffix = statute ? UNIT_FEET : UNIT_METERS;
        if (displayVal >= 10000) {
            var kVal = displayVal.toFloat() / 1000.0f;
            return kVal.format("%.1f") + "k " + suffix;
        }
        return formatWithCommas(displayVal) + " " + suffix;
    }

    (:glance)
    function formatShortMonthDay(isoDate as String) as String {
        if (isoDate.length() < 10) {
            return isoDate;
        }
        var monthPart = isoDate.substring(5, 7) as String;
        var dayPart = isoDate.substring(8, 10) as String;
        return monthPart + "/" + dayPart;
    }

    (:glance)
    function formatDurationSeconds(totalSeconds as Number) as String {
        var safe = totalSeconds < 0 ? 0 : totalSeconds;
        var hours = safe / 3600;
        var minutes = (safe % 3600) / 60;
        var seconds = safe % 60;
        if (hours > 0) {
            return hours.format("%d") + ":" + minutes.format("%02d") + ":" + seconds.format("%02d");
        }
        return minutes.format("%02d") + ":" + seconds.format("%02d");
    }
}
