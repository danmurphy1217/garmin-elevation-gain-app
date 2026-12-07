import Toybox.Application.Storage;
import Toybox.Lang;

(:glance, :background)
module WeeklyVertModels {
    const KEY_SCHEMA_VERSION = "schema_version";
    const KEY_GENERATED_AT = "generated_at";
    const KEY_CURRENT_WEEK = "current_week";
    const KEY_WEEKS = "weeks";
    const KEY_START_DATE = "start_date";
    const KEY_END_DATE = "end_date";
    const KEY_TOTAL_M = "total_m";
    const KEY_OUTDOOR_M = "outdoor_m";
    const KEY_INDOOR_M = "indoor_m";
    const KEY_ACTIVITY_COUNT = "activity_count";
    const KEY_BY_SPORT = "by_sport";
    const KEY_SPORT = "sport";
    const KEY_LABEL = "label";
    const KEY_ASCENT_M = "ascent_m";
    const KEY_IS_INDOOR = "is_indoor";
    const KEY_COUNT = "count";

    const SUPPORTED_SCHEMA_VERSION = 1;

    (:glance, :background)
    class SportBreakdownModel {
        public var sport as String;
        public var label as String;
        public var ascentM as Float;
        public var isIndoor as Boolean;
        public var count as Number;

        public function initialize(
            sportVal as String,
            labelVal as String,
            ascentMVal as Float,
            isIndoorVal as Boolean,
            countVal as Number
        ) {
            sport = sportVal;
            label = labelVal;
            ascentM = ascentMVal;
            isIndoor = isIndoorVal;
            count = countVal;
        }

        public function toDictionary() as Dictionary<Storage.KeyType, Storage.ValueType> {
            return {
                KEY_SPORT => sport,
                KEY_LABEL => label,
                KEY_ASCENT_M => ascentM,
                KEY_IS_INDOOR => isIndoor,
                KEY_COUNT => count,
            } as Dictionary<Storage.KeyType, Storage.ValueType>;
        }
    }

    (:glance, :background)
    class WeekBucketModel {
        public var startDate as String;
        public var totalM as Float;
        public var outdoorM as Float;
        public var indoorM as Float;

        public function initialize(
            startDateVal as String,
            totalMVal as Float,
            outdoorMVal as Float,
            indoorMVal as Float
        ) {
            startDate = startDateVal;
            totalM = totalMVal;
            outdoorM = outdoorMVal;
            indoorM = indoorMVal;
        }

        public function toDictionary() as Dictionary<Storage.KeyType, Storage.ValueType> {
            return {
                KEY_START_DATE => startDate,
                KEY_TOTAL_M => totalM,
                KEY_OUTDOOR_M => outdoorM,
                KEY_INDOOR_M => indoorM,
            } as Dictionary<Storage.KeyType, Storage.ValueType>;
        }
    }

    (:glance, :background)
    class CurrentWeekModel {
        public var startDate as String;
        public var endDate as String;
        public var totalM as Float;
        public var outdoorM as Float;
        public var indoorM as Float;
        public var activityCount as Number;
        public var bySport as Array<SportBreakdownModel>;

        public function initialize(
            startDateVal as String,
            endDateVal as String,
            totalMVal as Float,
            outdoorMVal as Float,
            indoorMVal as Float,
            activityCountVal as Number,
            bySportVal as Array<SportBreakdownModel>
        ) {
            startDate = startDateVal;
            endDate = endDateVal;
            totalM = totalMVal;
            outdoorM = outdoorMVal;
            indoorM = indoorMVal;
            activityCount = activityCountVal;
            bySport = bySportVal;
        }

        public function toDictionary() as Dictionary<Storage.KeyType, Storage.ValueType> {
            var sportDicts = new Array<Storage.ValueType>[bySport.size()];
            for (var i = 0; i < bySport.size(); i += 1) {
                sportDicts[i] = bySport[i].toDictionary();
            }
            return {
                KEY_START_DATE => startDate,
                KEY_END_DATE => endDate,
                KEY_TOTAL_M => totalM,
                KEY_OUTDOOR_M => outdoorM,
                KEY_INDOOR_M => indoorM,
                KEY_ACTIVITY_COUNT => activityCount,
                KEY_BY_SPORT => sportDicts,
            } as Dictionary<Storage.KeyType, Storage.ValueType>;
        }
    }

    (:glance, :background)
    class WeeklyVertSummaryModel {
        public var generatedAt as String;
        public var currentWeek as CurrentWeekModel;
        public var weeks as Array<WeekBucketModel>;

        public function initialize(
            generatedAtVal as String,
            currentWeekVal as CurrentWeekModel,
            weeksVal as Array<WeekBucketModel>
        ) {
            generatedAt = generatedAtVal;
            currentWeek = currentWeekVal;
            weeks = weeksVal;
        }

        public function toDictionary() as Dictionary<Storage.KeyType, Storage.ValueType> {
            var weekDicts = new Array<Storage.ValueType>[weeks.size()];
            for (var i = 0; i < weeks.size(); i += 1) {
                weekDicts[i] = weeks[i].toDictionary();
            }
            return {
                KEY_SCHEMA_VERSION => SUPPORTED_SCHEMA_VERSION,
                KEY_GENERATED_AT => generatedAt,
                KEY_CURRENT_WEEK => currentWeek.toDictionary(),
                KEY_WEEKS => weekDicts,
            } as Dictionary<Storage.KeyType, Storage.ValueType>;
        }
    }

    (:glance, :background)
    function asFloat(raw as Object?) as Float? {
        if (raw instanceof Float) {
            return raw;
        }
        if (raw instanceof Number) {
            return raw.toFloat();
        }
        if (raw instanceof Double) {
            return raw.toFloat();
        }
        return null;
    }

    (:glance, :background)
    function asNumber(raw as Object?) as Number? {
        if (raw instanceof Number) {
            return raw;
        }
        if (raw instanceof Float) {
            return raw.toNumber();
        }
        if (raw instanceof Double) {
            return raw.toNumber();
        }
        return null;
    }

    (:glance, :background)
    function dictGet(dict as Dictionary, key as String) as Object? {
        var val = dict.get(key);
        if (val instanceof Object) {
            return val;
        }
        return null;
    }

    (:glance, :background)
    function arrayGet(arr as Array, idx as Number) as Object? {
        var val = arr[idx];
        if (val instanceof Object) {
            return val;
        }
        return null;
    }

    (:glance, :background)
    function parseSummary(raw as Object?) as WeeklyVertSummaryModel? {
        if (!(raw instanceof Dictionary)) {
            return null;
        }
        var dict = raw as Dictionary;
        var version = asNumber(dictGet(dict, KEY_SCHEMA_VERSION));
        if (version == null || version != SUPPORTED_SCHEMA_VERSION) {
            return null;
        }

        var generatedAtRaw = dictGet(dict, KEY_GENERATED_AT);
        if (!(generatedAtRaw instanceof String)) {
            return null;
        }

        var currentWeek = parseCurrentWeek(dictGet(dict, KEY_CURRENT_WEEK));
        if (currentWeek == null) {
            return null;
        }

        var weeksRaw = dictGet(dict, KEY_WEEKS);
        if (!(weeksRaw instanceof Array)) {
            return null;
        }
        var rawWeekArr = weeksRaw as Array;
        var weeks = new Array<WeekBucketModel>[0];
        for (var i = 0; i < rawWeekArr.size(); i += 1) {
            var bucket = parseWeekBucket(arrayGet(rawWeekArr, i));
            if (bucket != null) {
                weeks.add(bucket);
            }
        }
        if (weeks.size() == 0) {
            return null;
        }

        return new WeeklyVertSummaryModel(generatedAtRaw, currentWeek, weeks);
    }

    (:glance, :background)
    function parseCurrentWeek(raw as Object?) as CurrentWeekModel? {
        if (!(raw instanceof Dictionary)) {
            return null;
        }
        var dict = raw as Dictionary;
        var startDate = dictGet(dict, KEY_START_DATE);
        var endDate = dictGet(dict, KEY_END_DATE);
        var totalM = asFloat(dictGet(dict, KEY_TOTAL_M));
        var outdoorM = asFloat(dictGet(dict, KEY_OUTDOOR_M));
        var indoorM = asFloat(dictGet(dict, KEY_INDOOR_M));
        var actCount = asNumber(dictGet(dict, KEY_ACTIVITY_COUNT));

        if (
            !(startDate instanceof String) ||
            !(endDate instanceof String) ||
            totalM == null ||
            outdoorM == null ||
            indoorM == null ||
            actCount == null
        ) {
            return null;
        }

        var bySport = new Array<SportBreakdownModel>[0];
        var rawSports = dictGet(dict, KEY_BY_SPORT);
        if (rawSports instanceof Array) {
            var arr = rawSports as Array;
            for (var i = 0; i < arr.size(); i += 1) {
                var parsed = parseSportBreakdown(arrayGet(arr, i));
                if (parsed != null) {
                    bySport.add(parsed);
                }
            }
        }

        return new CurrentWeekModel(
            startDate,
            endDate,
            totalM,
            outdoorM,
            indoorM,
            actCount,
            bySport
        );
    }

    (:glance, :background)
    function parseWeekBucket(raw as Object?) as WeekBucketModel? {
        if (!(raw instanceof Dictionary)) {
            return null;
        }
        var dict = raw as Dictionary;
        var startDate = dictGet(dict, KEY_START_DATE);
        var totalM = asFloat(dictGet(dict, KEY_TOTAL_M));
        var outdoorM = asFloat(dictGet(dict, KEY_OUTDOOR_M));
        var indoorM = asFloat(dictGet(dict, KEY_INDOOR_M));

        if (!(startDate instanceof String) || totalM == null || outdoorM == null || indoorM == null) {
            return null;
        }
        return new WeekBucketModel(startDate, totalM, outdoorM, indoorM);
    }

    (:glance, :background)
    function parseSportBreakdown(raw as Object?) as SportBreakdownModel? {
        if (!(raw instanceof Dictionary)) {
            return null;
        }
        var dict = raw as Dictionary;
        var sport = dictGet(dict, KEY_SPORT);
        var label = dictGet(dict, KEY_LABEL);
        var ascentM = asFloat(dictGet(dict, KEY_ASCENT_M));
        var isIndoor = dictGet(dict, KEY_IS_INDOOR);
        var count = asNumber(dictGet(dict, KEY_COUNT));

        if (
            !(sport instanceof String) ||
            !(label instanceof String) ||
            ascentM == null ||
            !(isIndoor instanceof Boolean) ||
            count == null
        ) {
            return null;
        }
        return new SportBreakdownModel(sport, label, ascentM, isIndoor, count);
    }
}
