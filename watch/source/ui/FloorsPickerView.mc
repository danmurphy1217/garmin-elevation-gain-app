import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

class FloorsPickerView extends WatchUi.View {
    private const MAX_FLOORS = 2000;
    private const STEP_FINE = 1;
    private const STEP_COARSE = 10;

    private var _floors as Number;
    private var _stepSize as Number = STEP_FINE;

    public function initialize(initialFloors as Number) {
        View.initialize();
        _floors = initialFloors < 0 ? 0 : (initialFloors > MAX_FLOORS ? MAX_FLOORS : initialFloors);
    }

    public function getFloors() as Number {
        return _floors;
    }

    public function increment() as Void {
        _floors += _stepSize;
        if (_floors > MAX_FLOORS) {
            _floors = MAX_FLOORS;
        }
        WatchUi.requestUpdate();
    }

    public function decrement() as Void {
        _floors -= _stepSize;
        if (_floors < 0) {
            _floors = 0;
        }
        WatchUi.requestUpdate();
    }

    public function toggleStepSize() as Void {
        _stepSize = _stepSize == STEP_FINE ? STEP_COARSE : STEP_FINE;
        WatchUi.requestUpdate();
    }

    public function onUpdate(dc as Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var statute = ElevationFormat.useStatuteUnits();

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.16f).toNumber(),
            Graphics.FONT_XTINY,
            "FLOORS CLIMBED",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.43f).toNumber(),
            Graphics.FONT_NUMBER_HOT,
            _floors.toString(),
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        var meters = ElevationFormat.floorsToMeters(_floors);
        var elevText = "= " + ElevationFormat.formatElevation(meters, statute);
        dc.setColor(Graphics.COLOR_ORANGE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.65f).toNumber(),
            Graphics.FONT_SMALL,
            elevText,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        var stepHint = "MENU: step +/-" + _stepSize.toString();
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.78f).toNumber(),
            Graphics.FONT_XTINY,
            stepHint,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        dc.setColor(Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            (h * 0.89f).toNumber(),
            Graphics.FONT_XTINY,
            "START: Save",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );
    }
}

class FloorsPickerDelegate extends WatchUi.BehaviorDelegate {
    private var _recorderView as StairRecorderView;
    private var _pickerView as FloorsPickerView;

    public function initialize(recorderView as StairRecorderView, pickerView as FloorsPickerView) {
        BehaviorDelegate.initialize();
        _recorderView = recorderView;
        _pickerView = pickerView;
    }

    public function onPreviousPage() as Boolean {
        _pickerView.increment();
        return true;
    }

    public function onNextPage() as Boolean {
        _pickerView.decrement();
        return true;
    }

    public function onMenu() as Boolean {
        _pickerView.toggleStepSize();
        return true;
    }

    public function onSelect() as Boolean {
        _recorderView.saveWithFloors(_pickerView.getFloors());
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }

    public function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}
