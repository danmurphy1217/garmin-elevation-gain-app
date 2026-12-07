import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

(:background)
class ElevationVertApp extends Application.AppBase {
    private const BACKGROUND_SYNC_INTERVAL_SECONDS = 1800; // 30 minutes
    private var _historyView as WeeklyHistoryView? = null;

    public function initialize() {
        AppBase.initialize();
    }

    (:glance, :typecheck(disableBackgroundCheck))
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new WeeklyVertGlanceView()];
    }

    (:background, :typecheck(disableGlanceCheck))
    public function getServiceDelegate() as [System.ServiceDelegate] {
        return [new VertSyncServiceDelegate()];
    }

    (:typecheck([disableGlanceCheck, disableBackgroundCheck]))
    public function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        registerBackgroundSync();
        var cached = SummaryStorage.loadSummary();
        if (cached != null) {
            ComplicationPublisher.publishSummary(cached);
        }
        _historyView = new WeeklyHistoryView();
        var view = _historyView as WeeklyHistoryView;
        return [view, new WeeklyHistoryDelegate(view)];
    }

    (:typecheck([disableGlanceCheck, disableBackgroundCheck]))
    public function onSettingsChanged() as Void {
        if (_historyView != null) {
            (_historyView as WeeklyHistoryView).refreshFromWorker();
        }
    }

    (:typecheck([disableGlanceCheck, disableBackgroundCheck]))
    public function onBackgroundData(data as Application.PersistableType) as Void {
        if (_historyView != null) {
            (_historyView as WeeklyHistoryView).reloadFromStorage();
        }
    }

    (:typecheck([disableGlanceCheck, disableBackgroundCheck]))
    private function registerBackgroundSync() as Void {
        if (!(Toybox has :Background)) {
            return;
        }
        try {
            Background.registerForTemporalEvent(new Time.Duration(BACKGROUND_SYNC_INTERVAL_SECONDS));
        } catch (ex) {
            // Safe no-op if temporal registration is disallowed in current app state.
        }
    }
}
