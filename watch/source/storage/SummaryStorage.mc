import Toybox.Application.Storage;
import Toybox.Lang;

(:glance, :background)
module SummaryStorage {
    const STORAGE_KEY_SUMMARY = "weekly_vert_summary_v1";

    (:glance, :background)
    function loadSummary() as WeeklyVertModels.WeeklyVertSummaryModel? {
        var raw = Storage.getValue(STORAGE_KEY_SUMMARY);
        return WeeklyVertModels.parseSummary(raw);
    }

    (:glance, :background)
    function saveSummary(summary as WeeklyVertModels.WeeklyVertSummaryModel) as Void {
        Storage.setValue(STORAGE_KEY_SUMMARY, summary.toDictionary());
    }
}
