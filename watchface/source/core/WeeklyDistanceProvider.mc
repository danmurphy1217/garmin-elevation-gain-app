import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;

module WeeklyDistanceProvider {
    function computeCurrentWeekDistanceMeters() as Float {
        if (!(Toybox has :UserProfile) || !(UserProfile has :getUserActivityHistory)) {
            return 0.0f;
        }
        try {
            var now = Time.now();
            var info = Gregorian.info(now, Time.FORMAT_SHORT);
            var dow = info.day_of_week instanceof Number ? (info.day_of_week as Number) : 2;
            var elapsedSec = WatchFaceFormat.secondsSinceMondayStart(
                dow,
                info.hour,
                info.min,
                info.sec
            );
            var mondayStartEpoch = now.value() - elapsedSec;

            var iter = UserProfile.getUserActivityHistory();
            var sample = iter.next();
            var totalMeters = 0.0f;

            while (sample != null) {
                var startTime = sample.startTime;
                var dist = sample.distance;
                if (startTime != null && dist != null && startTime.value() >= mondayStartEpoch && dist > 0) {
                    totalMeters += dist.toFloat();
                }
                sample = iter.next();
            }
            return totalMeters;
        } catch (ex) {
            return 0.0f;
        }
    }
}
