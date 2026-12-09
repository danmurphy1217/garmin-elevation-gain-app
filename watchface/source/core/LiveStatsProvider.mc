import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;

module LiveStatsProvider {
    function getBatteryPercent() as Number {
        var stats = System.getSystemStats();
        var raw = stats.battery;
        var pct = Math.round(raw).toNumber();
        if (pct < 0) {
            return 0;
        }
        if (pct > 100) {
            return 100;
        }
        return pct;
    }

    function getCurrentHeartRate() as Number? {
        var actInfo = Activity.getActivityInfo();
        if (actInfo != null && actInfo.currentHeartRate != null) {
            var hr = actInfo.currentHeartRate as Number;
            if (hr > 0 && hr < 255) {
                return hr;
            }
        }
        if (Toybox has :ActivityMonitor && ActivityMonitor has :getHeartRateHistory) {
            try {
                var iter = ActivityMonitor.getHeartRateHistory(5, true);
                var sample = iter.next();
                while (sample != null) {
                    if (sample.heartRate != null && sample.heartRate != ActivityMonitor.INVALID_HR_SAMPLE) {
                        var histHr = sample.heartRate as Number;
                        if (histHr > 0 && histHr < 255) {
                            return histHr;
                        }
                    }
                    sample = iter.next();
                }
            } catch (ex) {
                return null;
            }
        }
        return null;
    }
}
