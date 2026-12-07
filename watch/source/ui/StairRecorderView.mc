import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.ActivityRecording;
import Toybox.FitContributor;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Sensor;
import Toybox.Timer;
import Toybox.WatchUi;

class StairRecorderView extends WatchUi.View {
    private const FIT_FIELD_INDOOR_ASCENT_ID = 0;
    private const FIT_FIELD_FLOORS_CLIMBED_ID = 1;
    private const FIT_NAME_INDOOR_ASCENT = "indoor_ascent_m";
    private const FIT_NAME_FLOORS_CLIMBED = "floors_climbed";
    private const FIT_UNITS_METERS = "m";
    private const FIT_UNITS_FLOORS = "floors";
    private const ACTIVITY_TITLE = "Stair Stepper";

    private var _session as ActivityRecording.Session? = null;
    private var _ascentField as FitContributor.Field? = null;
    private var _floorsField as FitContributor.Field? = null;
    private var _timer as Timer.Timer? = null;
    private var _startSteps as Number = 0;
    private var _liveHeartRate as Number? = null;
    private var _isRecording as Boolean = false;

    public function initialize() {
        View.initialize();
    }

    public function onShow() as Void {
        Sensor.setEnabledSensors([Sensor.SENSOR_HEARTRATE]);
        Sensor.enableSensorEvents(method(:onSensor));
        if (_timer == null) {
            _timer = new Timer.Timer();
            (_timer as Timer.Timer).start(method(:onTick), 1000, true);
        }
    }

    public function onHide() as Void {
        Sensor.enableSensorEvents(null);
        if (_timer != null) {
            (_timer as Timer.Timer).stop();
            _timer = null;
        }
    }

    public function onSensor(info as Sensor.Info) as Void {
        _liveHeartRate = info.heartRate;
    }

    public function onTick() as Void {
        WatchUi.requestUpdate();
    }

    public function isRecording() as Boolean {
        return _isRecording;
    }

    public function hasActiveSession() as Boolean {
        return _session != null;
    }

    public function startOrResume() as Void {
        if (_session == null) {
            // Preserve native Stair Stepper sport/subSport (Decision D6).
            _session = ActivityRecording.createSession({
                :name => ACTIVITY_TITLE,
                :sport => Activity.SPORT_FITNESS_EQUIPMENT,
                :subSport => Activity.SUB_SPORT_STAIR_CLIMBING,
            });
            var sess = _session as ActivityRecording.Session;
            _ascentField = sess.createField(
                FIT_NAME_INDOOR_ASCENT,
                FIT_FIELD_INDOOR_ASCENT_ID,
                FitContributor.DATA_TYPE_FLOAT,
                {
                    :mesgType => FitContributor.MESG_TYPE_SESSION,
                    :units => FIT_UNITS_METERS,
                }
            );
            _floorsField = sess.createField(
                FIT_NAME_FLOORS_CLIMBED,
                FIT_FIELD_FLOORS_CLIMBED_ID,
                FitContributor.DATA_TYPE_FLOAT,
                {
                    :mesgType => FitContributor.MESG_TYPE_SESSION,
                    :units => FIT_UNITS_FLOORS,
                }
            );
            var monitorInfo = ActivityMonitor.getInfo();
            _startSteps = (monitorInfo != null && monitorInfo.steps != null) ? (monitorInfo.steps as Number) : 0;
        }

        (_session as ActivityRecording.Session).start();
        _isRecording = true;
        WatchUi.requestUpdate();
    }

    public function pauseSession() as Void {
        if (_session != null && _isRecording) {
            (_session as ActivityRecording.Session).stop();
            _isRecording = false;
            WatchUi.requestUpdate();
        }
    }

    public function getEstimatedFloors() as Number {
        var monitorInfo = ActivityMonitor.getInfo();
        var currentSteps = (monitorInfo != null && monitorInfo.steps != null) ? (monitorInfo.steps as Number) : _startSteps;
        var deltaSteps = currentSteps - _startSteps;
        if (deltaSteps < 0) {
            deltaSteps = 0;
        }
        return ElevationFormat.stepsToEstimatedFloors(
            deltaSteps,
            WeeklyVertClient.getConfiguredStepHeightCm()
        );
    }

    public function saveWithFloors(floors as Number) as Void {
        if (_session == null) {
            return;
        }
        var ascentM = ElevationFormat.floorsToMeters(floors);
        if (_ascentField != null) {
            (_ascentField as FitContributor.Field).setData(ascentM);
        }
        if (_floorsField != null) {
            (_floorsField as FitContributor.Field).setData(floors.toFloat());
        }
        var sess = _session as ActivityRecording.Session;
        if (_isRecording) {
            sess.stop();
        }
        sess.save();
        _session = null;
        _ascentField = null;
        _floorsField = null;
        _isRecording = false;
    }

    public function discardSession() as Void {
        if (_session != null) {
            var sess = _session as ActivityRecording.Session;
            if (_isRecording) {
                sess.stop();
            }
            sess.discard();
            _session = null;
            _ascentField = null;
            _floorsField = null;
            _isRecording = false;
        }
    }

    public function onUpdate(dc as Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;

        // Status ring around screen edge.
        var ringColor = _isRecording
            ? Graphics.COLOR_GREEN
            : (_session != null ? Graphics.COLOR_ORANGE : Graphics.COLOR_DK_GRAY);
        dc.setColor(ringColor, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(4);
        dc.drawCircle(cx, h / 2, (w < h ? w : h) / 2 - 4);
        dc.setPenWidth(1);

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.16f).toNumber(),
            Graphics.FONT_XTINY,
            ACTIVITY_TITLE.toUpper(),
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        var elapsedSec = 0;
        var actInfo = Activity.getActivityInfo();
        if (actInfo != null && actInfo.timerTime != null) {
            elapsedSec = ((actInfo.timerTime as Number) / 1000);
        }

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.38f).toNumber(),
            Graphics.FONT_NUMBER_MEDIUM,
            ElevationFormat.formatDurationSeconds(elapsedSec),
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        var hr = _liveHeartRate;
        if (hr == null && actInfo != null) {
            hr = actInfo.currentHeartRate;
        }
        var hrText = hr != null ? ("HR " + hr.toString()) : "HR --";
        dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.60f).toNumber(),
            Graphics.FONT_SMALL,
            hrText,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        var estFloors = getEstimatedFloors();
        var estText = "Est " + estFloors.toString() + " fl";
        dc.setColor(Graphics.COLOR_ORANGE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.74f).toNumber(),
            Graphics.FONT_XTINY,
            estText,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        var prompt = _isRecording ? "START: Pause" : (_session != null ? "Paused" : "START: Begin");
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.87f).toNumber(),
            Graphics.FONT_XTINY,
            prompt,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );
    }
}

class StairRecorderDelegate extends WatchUi.BehaviorDelegate {
    private var _view as StairRecorderView;

    public function initialize(view as StairRecorderView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    public function onSelect() as Boolean {
        if (!_view.hasActiveSession()) {
            _view.startOrResume();
            return true;
        }
        if (_view.isRecording()) {
            _view.pauseSession();
            showPauseMenu();
            return true;
        }
        showPauseMenu();
        return true;
    }

    public function onBack() as Boolean {
        if (!_view.hasActiveSession()) {
            WatchUi.popView(WatchUi.SLIDE_RIGHT);
            return true;
        }
        if (_view.isRecording()) {
            _view.pauseSession();
        }
        showPauseMenu();
        return true;
    }

    private function showPauseMenu() as Void {
        var menu = new WatchUi.Menu2({ :title => "Stair Stepper" });
        menu.addItem(new WatchUi.MenuItem("Resume", null, :resume, null));
        menu.addItem(new WatchUi.MenuItem("Save (Enter Floors)", null, :save, null));
        menu.addItem(new WatchUi.MenuItem("Discard", null, :discard, null));
        WatchUi.pushView(menu, new StairPauseMenuDelegate(_view), WatchUi.SLIDE_UP);
    }
}

class StairPauseMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _recorderView as StairRecorderView;

    public function initialize(recorderView as StairRecorderView) {
        Menu2InputDelegate.initialize();
        _recorderView = recorderView;
    }

    public function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :resume) {
            WatchUi.popView(WatchUi.SLIDE_DOWN);
            _recorderView.startOrResume();
        } else if (id == :save) {
            var initialFloors = _recorderView.getEstimatedFloors();
            var pickerView = new FloorsPickerView(initialFloors);
            WatchUi.switchToView(
                pickerView,
                new FloorsPickerDelegate(_recorderView, pickerView),
                WatchUi.SLIDE_LEFT
            );
        } else if (id == :discard) {
            _recorderView.discardSession();
            WatchUi.popView(WatchUi.SLIDE_DOWN);
            WatchUi.popView(WatchUi.SLIDE_RIGHT);
        }
    }

    public function onBack() as Void {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
    }
}
