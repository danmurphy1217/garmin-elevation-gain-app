import Toybox.Application.Properties;
import Toybox.Communications;
import Toybox.Lang;

module WeeklyVertClient {
    const PROP_API_URL = "api_url";
    const PROP_API_TOKEN = "api_token";
    const PROP_STEP_HEIGHT_CM = "step_height_cm";
    const DEFAULT_STEP_HEIGHT_CM = 20;

    const HEADER_AUTHORIZATION = "Authorization";
    const HEADER_ACCEPT = "Accept";
    const BEARER_PREFIX = "Bearer ";
    const CONTENT_TYPE_JSON = "application/json";

    const HTTP_OK = 200;
    const HTTP_UNAUTHORIZED = 401;
    const HTTP_FORBIDDEN = 403;

    enum FetchStatus {
        STATUS_OK = 0,
        STATUS_NOT_CONFIGURED = 1,
        STATUS_NETWORK_ERROR = 2,
        STATUS_UNAUTHORIZED = 3,
        STATUS_PARSE_ERROR = 4,
    }

    function getConfiguredStepHeightCm() as Number {
        var raw = Properties.getValue(PROP_STEP_HEIGHT_CM);
        if (raw instanceof Number && raw >= 10 && raw <= 40) {
            return raw;
        }
        return DEFAULT_STEP_HEIGHT_CM;
    }

    function getConfiguredApiUrl() as String {
        var raw = Properties.getValue(PROP_API_URL);
        if (raw instanceof String) {
            return raw;
        }
        return "";
    }

    function getConfiguredApiToken() as String {
        var raw = Properties.getValue(PROP_API_TOKEN);
        if (raw instanceof String) {
            return raw;
        }
        return "";
    }

    class FetchRunner {
        private var _callback as Method(status as FetchStatus, summary as WeeklyVertModels.WeeklyVertSummaryModel?) as Void;

        public function initialize(
            callback as Method(status as FetchStatus, summary as WeeklyVertModels.WeeklyVertSummaryModel?) as Void
        ) {
            _callback = callback;
        }

        public function fetchWeeklyVert() as Void {
            var url = getConfiguredApiUrl();
            var token = getConfiguredApiToken();
            if (url.length() == 0 || token.length() == 0) {
                _callback.invoke(STATUS_NOT_CONFIGURED, null);
                return;
            }

            var options = {
                :method => Communications.HTTP_REQUEST_METHOD_GET,
                :headers => {
                    HEADER_AUTHORIZATION => BEARER_PREFIX + token,
                    HEADER_ACCEPT => CONTENT_TYPE_JSON,
                },
                :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
            };

            Communications.makeWebRequest(url, null, options, method(:onResponse));
        }

        public function onResponse(
            responseCode as Number,
            data as Dictionary or String or Null
        ) as Void {
            if (responseCode == HTTP_UNAUTHORIZED || responseCode == HTTP_FORBIDDEN) {
                _callback.invoke(STATUS_UNAUTHORIZED, null);
                return;
            }
            if (responseCode != HTTP_OK || data == null) {
                _callback.invoke(STATUS_NETWORK_ERROR, null);
                return;
            }

            var summary = WeeklyVertModels.parseSummary(data);
            if (summary == null) {
                _callback.invoke(STATUS_PARSE_ERROR, null);
                return;
            }

            SummaryStorage.saveSummary(summary);
            _callback.invoke(STATUS_OK, summary);
        }
    }
}
