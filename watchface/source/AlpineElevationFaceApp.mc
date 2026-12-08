import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class AlpineElevationFaceApp extends Application.AppBase {
    private var _view as AlpineElevationFaceView? = null;

    public function initialize() {
        AppBase.initialize();
    }

    public function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        _view = new AlpineElevationFaceView();
        var view = _view as AlpineElevationFaceView;
        return [view, new AlpineElevationFaceDelegate(view)];
    }

    public function onSettingsChanged() as Void {
        if (_view != null) {
            (_view as AlpineElevationFaceView).reloadThemeSetting();
        }
        WatchUi.requestUpdate();
    }
}
