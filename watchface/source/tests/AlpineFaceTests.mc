import Toybox.Lang;
import Toybox.Test;

module AlpineFaceTests {
    (:test)
    function testTimeAndMeridiemFormatting(logger as Test.Logger) as Boolean {
        Test.assertEqual(WatchFaceFormat.formatHour(0, false), "12");
        Test.assertEqual(WatchFaceFormat.formatHour(13, false), "1");
        Test.assertEqual(WatchFaceFormat.formatHour(10, false), "10");
        Test.assertEqual(WatchFaceFormat.formatHour(5, true), "05");
        Test.assertEqual(WatchFaceFormat.formatMinute(7), "07");
        Test.assertEqual(WatchFaceFormat.formatMinute(52), "52");
        Test.assertEqual(WatchFaceFormat.formatMeridiem(9, false), "AM");
        Test.assertEqual(WatchFaceFormat.formatMeridiem(18, false), "PM");
        Test.assertEqual(WatchFaceFormat.formatMeridiem(18, true), "24H");
        return true;
    }

    (:test)
    function testDistanceAndElevationLedgerFormatting(logger as Test.Logger) as Boolean {
        Test.assertEqual(WatchFaceFormat.formatDistanceWithUnit(0.0f, true), "0.0MI");
        Test.assertEqual(WatchFaceFormat.formatDistanceWithUnit(-50.0f, true), "0.0MI");
        Test.assertEqual(WatchFaceFormat.formatDistanceWithUnit(16093.44f, true), "10.0MI");
        Test.assertEqual(WatchFaceFormat.formatDistanceWithUnit(10000.0f, false), "10.0KM");
        Test.assertEqual(WatchFaceFormat.formatDistanceWithUnit(165000.0f, true), "103MI");

        Test.assertEqual(WatchFaceFormat.formatElevationLedgerValue("400 ft", true), "400FT");
        Test.assertEqual(WatchFaceFormat.formatElevationLedgerValue("11.5k ft", true), "11.5KFT");
        Test.assertEqual(WatchFaceFormat.formatElevationLedgerValue("122 m", false), "122M");
        Test.assertEqual(WatchFaceFormat.formatElevationLedgerValue("--", true), "--");
        Test.assertEqual(WatchFaceFormat.formatElevationFromNumeric(121.92f, true), "400");
        Test.assertEqual(WatchFaceFormat.formatElevationFromNumeric(3500.0f, true), "11.5K");
        return true;
    }

    (:test)
    function testSunTimeAndArcProgress(logger as Test.Logger) as Boolean {
        var sunrise = 7 * 3600 + 5 * 60;
        var sunset = 16 * 3600 + 31 * 60;
        Test.assertEqual(WatchFaceFormat.formatSecondsOfDayTime(sunrise, true), "07:05");
        Test.assertEqual(WatchFaceFormat.formatSecondsOfDayTime(17 * 3600 + 30 * 60, false), "5:30");

        // Pre-dawn -> next event is Sunrise
        var preDawn = WatchFaceFormat.resolveNextSunEvent(5 * 3600, sunrise, sunset);
        Test.assertEqual(preDawn.eventType, WatchFaceFormat.SUN_EVENT_SUNRISE);
        Test.assertEqual(preDawn.eventSec as Number, sunrise);

        // Midday -> next event is Sunset
        var daytime = WatchFaceFormat.resolveNextSunEvent(12 * 3600, sunrise, sunset);
        Test.assertEqual(daytime.eventType, WatchFaceFormat.SUN_EVENT_SUNSET);
        Test.assertEqual(daytime.eventSec as Number, sunset);

        // Post-sunset -> wraps to tomorrow's Sunrise
        var evening = WatchFaceFormat.resolveNextSunEvent(20 * 3600, sunrise, sunset);
        Test.assertEqual(evening.eventType, WatchFaceFormat.SUN_EVENT_SUNRISE);
        Test.assertEqual(evening.eventSec as Number, sunrise);

        // Missing data -> SUN_EVENT_NONE
        var missing = WatchFaceFormat.resolveNextSunEvent(12 * 3600, null, null);
        Test.assertEqual(missing.eventType, WatchFaceFormat.SUN_EVENT_NONE);
        Test.assert(missing.eventSec == null);

        // Touch-and-hold flip between Sunrise and Sunset
        var flippedFromSunrise = WatchFaceFormat.flippedSunMode(WatchFaceFormat.SUN_EVENT_SUNRISE);
        Test.assertEqual(flippedFromSunrise, WatchFaceFormat.SUN_MODE_SUNSET);
        var forcedSunset = WatchFaceFormat.resolveSunEventForMode(flippedFromSunrise, 5 * 3600, sunrise, sunset);
        Test.assertEqual(forcedSunset.eventType, WatchFaceFormat.SUN_EVENT_SUNSET);
        Test.assertEqual(forcedSunset.eventSec as Number, sunset);

        var flippedFromSunset = WatchFaceFormat.flippedSunMode(WatchFaceFormat.SUN_EVENT_SUNSET);
        Test.assertEqual(flippedFromSunset, WatchFaceFormat.SUN_MODE_SUNRISE);
        var forcedSunrise = WatchFaceFormat.resolveSunEventForMode(flippedFromSunset, 12 * 3600, sunrise, sunset);
        Test.assertEqual(forcedSunrise.eventType, WatchFaceFormat.SUN_EVENT_SUNRISE);
        Test.assertEqual(forcedSunrise.eventSec as Number, sunrise);

        var midday = WatchFaceFormat.computeSunArcProgress(12 * 3600, 6 * 3600, 18 * 3600);
        Test.assert(midday > 0.49f && midday < 0.51f);
        var beforeDawn = WatchFaceFormat.computeSunArcProgress(4 * 3600, 6 * 3600, 18 * 3600);
        Test.assert(beforeDawn < 0.1f);
        var afterDusk = WatchFaceFormat.computeSunArcProgress(21 * 3600, 6 * 3600, 18 * 3600);
        Test.assert(afterDusk > 0.9f);
        return true;
    }

    (:test)
    function testSecondsSinceMondayStart(logger as Test.Logger) as Boolean {
        Test.assertEqual(WatchFaceFormat.secondsSinceMondayStart(2, 0, 0, 0), 0);
        Test.assertEqual(WatchFaceFormat.secondsSinceMondayStart(2, 1, 30, 5), 5405);
        Test.assertEqual(WatchFaceFormat.secondsSinceMondayStart(4, 0, 0, 0), 172800);
        Test.assertEqual(WatchFaceFormat.secondsSinceMondayStart(1, 0, 0, 0), 518400);
        return true;
    }

    (:test)
    function testBatterySegmentFill(logger as Test.Logger) as Boolean {
        // At 50%: segments 0 & 1 are 1.0, segment 2 is 0.5, segments 3 & 4 are 0.0
        Test.assertEqual(WatchFaceFormat.batterySegmentFill(50, 0, 5), 1.0f);
        Test.assertEqual(WatchFaceFormat.batterySegmentFill(50, 1, 5), 1.0f);
        var mid = WatchFaceFormat.batterySegmentFill(50, 2, 5);
        Test.assert(mid > 0.49f && mid < 0.51f);
        Test.assertEqual(WatchFaceFormat.batterySegmentFill(50, 3, 5), 0.0f);
        Test.assertEqual(WatchFaceFormat.batterySegmentFill(50, 4, 5), 0.0f);
        // At 80%: segments 0..3 full, segment 4 empty
        Test.assertEqual(WatchFaceFormat.batterySegmentFill(80, 3, 5), 1.0f);
        Test.assertEqual(WatchFaceFormat.batterySegmentFill(80, 4, 5), 0.0f);
        return true;
    }
}
