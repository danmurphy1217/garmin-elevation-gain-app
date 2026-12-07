import Toybox.Background;
import Toybox.Lang;
import Toybox.System;

(:background)
class VertSyncServiceDelegate extends System.ServiceDelegate {
    private var _fetcher as WeeklyVertClient.FetchRunner? = null;

    public function initialize() {
        ServiceDelegate.initialize();
    }

    public function onTemporalEvent() as Void {
        _fetcher = new WeeklyVertClient.FetchRunner(method(:onFetchComplete));
        (_fetcher as WeeklyVertClient.FetchRunner).fetchWeeklyVert();
    }

    public function onFetchComplete(
        status as WeeklyVertClient.FetchStatus,
        summary as WeeklyVertModels.WeeklyVertSummaryModel?
    ) as Void {
        if (status == WeeklyVertClient.STATUS_OK && summary != null) {
            ComplicationPublisher.publishSummary(summary);
            Background.exit(true);
            return;
        }
        Background.exit(false);
    }
}
