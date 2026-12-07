import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class ElevationVertApp extends Application.AppBase {
    private var _historyView as WeeklyHistoryView? = null;

    public function initialize() {
        AppBase.initialize();
    }

    (:glance)
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new WeeklyVertGlanceView()];
    }

    (:typecheck(disableGlanceCheck))
    public function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        _historyView = new WeeklyHistoryView();
        var view = _historyView as WeeklyHistoryView;
        return [view, new WeeklyHistoryDelegate(view)];
    }

    (:typecheck(disableGlanceCheck))
    public function onSettingsChanged() as Void {
        if (_historyView != null) {
            (_historyView as WeeklyHistoryView).refreshFromWorker();
        }
    }
}
