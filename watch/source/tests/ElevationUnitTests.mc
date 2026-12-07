import Toybox.Lang;
import Toybox.Test;

module ElevationUnitTests {
    (:test)
    function testFloorsToMeters(logger as Test.Logger) as Boolean {
        Test.assertEqual(ElevationFormat.floorsToMeters(0), 0.0f);
        Test.assertEqual(ElevationFormat.floorsToMeters(-5), 0.0f);
        var forty = ElevationFormat.floorsToMeters(40);
        Test.assert(forty > 121.9f && forty < 121.95f);
        var hundred = ElevationFormat.floorsToMeters(100);
        Test.assert(hundred > 304.79f && hundred < 304.81f);
        return true;
    }

    (:test)
    function testStepsToEstimatedFloors(logger as Test.Logger) as Boolean {
        Test.assertEqual(ElevationFormat.stepsToEstimatedFloors(0, 20), 0);
        Test.assertEqual(ElevationFormat.stepsToEstimatedFloors(1500, 0), 0);
        Test.assertEqual(ElevationFormat.stepsToEstimatedFloors(1524, 20), 100);
        return true;
    }

    (:test)
    function testFormatElevationAndCompact(logger as Test.Logger) as Boolean {
        Test.assertEqual(ElevationFormat.formatElevation(121.92f, true), "400 ft");
        Test.assertEqual(ElevationFormat.formatElevation(121.92f, false), "122 m");
        Test.assertEqual(ElevationFormat.formatElevation(-10.0f, true), "0 ft");
        Test.assertEqual(ElevationFormat.formatElevation(2566.4f, true), "8,420 ft");
        Test.assertEqual(ElevationFormat.formatCompactElevation(3500.0f, true), "11.5k ft");
        Test.assertEqual(ElevationFormat.formatCompactElevation(2566.4f, false), "2,566 m");
        return true;
    }

    (:test)
    function testDateAndDurationFormatting(logger as Test.Logger) as Boolean {
        Test.assertEqual(ElevationFormat.formatShortMonthDay("2026-12-06T21:15:00Z"), "12/06");
        Test.assertEqual(ElevationFormat.formatDurationSeconds(0), "00:00");
        Test.assertEqual(ElevationFormat.formatDurationSeconds(605), "10:05");
        Test.assertEqual(ElevationFormat.formatDurationSeconds(3661), "1:01:01");
        return true;
    }

    (:test)
    function testParseSummaryValidAndRoundTrip(logger as Test.Logger) as Boolean {
        var raw = {
            "schema_version" => 1,
            "generated_at" => "2026-12-06T21:15:00Z",
            "current_week" => {
                "start_date" => "2026-11-30",
                "end_date" => "2026-12-06",
                "total_m" => 1241.9f,
                "outdoor_m" => 1120.0f,
                "indoor_m" => 121.9f,
                "activity_count" => 3,
                "by_sport" => [
                    {
                        "sport" => "trail_running",
                        "label" => "Trail Run",
                        "ascent_m" => 1120.0f,
                        "is_indoor" => false,
                        "count" => 2,
                    },
                    {
                        "sport" => "stair_climbing",
                        "label" => "Stair Stepper",
                        "ascent_m" => 121.9f,
                        "is_indoor" => true,
                        "count" => 1,
                    },
                ],
            },
            "weeks" => [
                { "start_date" => "2026-11-30", "total_m" => 1241.9f, "outdoor_m" => 1120.0f, "indoor_m" => 121.9f },
                { "start_date" => "2026-11-23", "total_m" => 900.0f, "outdoor_m" => 900.0f, "indoor_m" => 0.0f },
            ],
        };

        var parsed = WeeklyVertModels.parseSummary(raw);
        Test.assert(parsed != null);
        var model = parsed as WeeklyVertModels.WeeklyVertSummaryModel;
        Test.assertEqual(model.currentWeek.startDate, "2026-11-30");
        Test.assertEqual(model.currentWeek.activityCount, 3);
        Test.assertEqual(model.currentWeek.bySport.size(), 2);
        Test.assertEqual(model.currentWeek.bySport[1].label, "Stair Stepper");
        Test.assertEqual(model.weeks.size(), 2);

        var roundTripped = WeeklyVertModels.parseSummary(model.toDictionary());
        Test.assert(roundTripped != null);
        Test.assertEqual((roundTripped as WeeklyVertModels.WeeklyVertSummaryModel).weeks.size(), 2);
        return true;
    }

    (:test)
    function testParseSummaryRejectsMalformedInput(logger as Test.Logger) as Boolean {
        Test.assert(WeeklyVertModels.parseSummary(null) == null);
        Test.assert(WeeklyVertModels.parseSummary("not-a-dict") == null);
        Test.assert(WeeklyVertModels.parseSummary({ "schema_version" => 99 }) == null);
        Test.assert(
            WeeklyVertModels.parseSummary({
                "schema_version" => 1,
                "generated_at" => "2026-12-06T21:15:00Z",
                "current_week" => {},
                "weeks" => [],
            }) == null
        );
        Test.assert(
            WeeklyVertModels.parseSummary({
                "schema_version" => 1,
                "generated_at" => "2026-12-06T21:15:00Z",
                "current_week" => {
                    "start_date" => "2026-11-30",
                    "end_date" => "2026-12-06",
                    "total_m" => 0.0f,
                    "outdoor_m" => 0.0f,
                    "indoor_m" => 0.0f,
                    "activity_count" => 0,
                    "by_sport" => [],
                },
                "weeks" => [],
            }) == null
        );
        return true;
    }
}
