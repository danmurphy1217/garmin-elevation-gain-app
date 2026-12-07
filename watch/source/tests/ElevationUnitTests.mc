import Toybox.Lang;
import Toybox.Test;

module ElevationUnitTests {
    (:test)
    function testFormatElevationAndCompact(logger as Test.Logger) as Boolean {
        Test.assertEqual(ElevationFormat.formatElevation(121.92f, true), "400 ft");
        Test.assertEqual(ElevationFormat.formatElevation(121.92f, false), "122 m");
        Test.assertEqual(ElevationFormat.formatElevation(-10.0f, true), "0 ft");
        Test.assertEqual(ElevationFormat.formatElevation(2566.4f, true), "8,420 ft");
        Test.assertEqual(ElevationFormat.formatCompactNumber(121.92f, true), "400");
        Test.assertEqual(ElevationFormat.formatCompactNumber(3500.0f, true), "11.5k");
        Test.assertEqual(ElevationFormat.formatCompactElevation(3500.0f, true), "11.5k ft");
        Test.assertEqual(ElevationFormat.formatCompactElevation(2566.4f, false), "2,566 m");
        return true;
    }

    (:test)
    function testDateFormatting(logger as Test.Logger) as Boolean {
        Test.assertEqual(ElevationFormat.formatShortMonthDay("2026-12-06T21:15:00Z"), "12/06");
        Test.assertEqual(ElevationFormat.formatShortMonthDay("2026-11-30"), "11/30");
        Test.assertEqual(ElevationFormat.formatShortMonthDay("short"), "short");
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

    (:test)
    function testChartTapMapsToExactWeek(logger as Test.Logger) as Boolean {
        // 6 bars spanning x=40..240 (width=200), y=126..210:
        // pos 0 (leftmost) = week 5 (oldest), pos 5 (rightmost) = week 0 (current week).
        Test.assertEqual(WeeklyChartLayout.weekIndexForTap(50, 170, 40, 200, 126, 210, 6), 5);
        Test.assertEqual(WeeklyChartLayout.weekIndexForTap(120, 170, 40, 200, 126, 210, 6), 3);
        Test.assertEqual(WeeklyChartLayout.weekIndexForTap(185, 170, 40, 200, 126, 210, 6), 1);
        Test.assertEqual(WeeklyChartLayout.weekIndexForTap(230, 170, 40, 200, 126, 210, 6), 0);
        // Slightly outside left/right edges still clamp into edge bars; header taps return -1.
        Test.assertEqual(WeeklyChartLayout.weekIndexForTap(24, 170, 40, 200, 126, 210, 6), 5);
        Test.assertEqual(WeeklyChartLayout.weekIndexForTap(255, 170, 40, 200, 126, 210, 6), 0);
        Test.assertEqual(WeeklyChartLayout.weekIndexForTap(140, 50, 40, 200, 126, 210, 6), -1);
        return true;
    }

    (:test)
    function testComplicationPayloadFormatting(logger as Test.Logger) as Boolean {
        var bucket = new WeeklyVertModels.WeekBucketModel("2026-11-30", 121.92f, 0.0f, 121.92f);
        var cw = new WeeklyVertModels.CurrentWeekModel(
            "2026-11-30",
            "2026-12-06",
            121.92f,
            0.0f,
            121.92f,
            1,
            new Array<WeeklyVertModels.SportBreakdownModel>[0]
        );
        var summary = new WeeklyVertModels.WeeklyVertSummaryModel(
            "2026-12-06T21:15:00Z",
            cw,
            [bucket]
        );

        var imperial = ComplicationPublisher.buildPayload(summary, true);
        var impVal = imperial.get(:value);
        var impLabel = imperial.get(:shortLabel);
        Test.assert(impVal instanceof String);
        Test.assert(impLabel instanceof String);
        Test.assertEqual(impVal as String, "400 ft");
        Test.assertEqual(impLabel as String, "VERT");

        var metric = ComplicationPublisher.buildPayload(summary, false);
        var metVal = metric.get(:value);
        var metLabel = metric.get(:shortLabel);
        Test.assert(metVal instanceof String);
        Test.assert(metLabel instanceof String);
        Test.assertEqual(metVal as String, "122 m");
        Test.assertEqual(metLabel as String, "VERT");
        return true;
    }
}
