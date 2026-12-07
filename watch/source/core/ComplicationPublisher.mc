import Toybox.Complications;
import Toybox.Lang;

(:background)
module ComplicationPublisher {
    const COMPLICATION_ID_WEEKLY_ELEV = 0;
    const SHORT_LABEL_ELEV = "ELEV";

    (:background)
    function buildPayload(
        summary as WeeklyVertModels.WeeklyVertSummaryModel,
        statute as Boolean
    ) as Complications.Data {
        var displayText = ElevationFormat.formatCompactElevation(summary.currentWeek.totalM, statute);
        return {
            :value => displayText,
            :shortLabel => SHORT_LABEL_ELEV,
        };
    }

    (:background)
    function publishSummary(summary as WeeklyVertModels.WeeklyVertSummaryModel) as Void {
        if (!(Toybox has :Complications)) {
            return;
        }
        try {
            var payload = buildPayload(summary, ElevationFormat.useStatuteUnits());
            Complications.updateComplication(COMPLICATION_ID_WEEKLY_ELEV, payload);
        } catch (ex) {
            // Safe no-op if complication publishing is temporarily unavailable.
        }
    }
}
