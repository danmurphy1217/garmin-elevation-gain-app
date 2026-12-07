# /// script
# requires-python = ">=3.12"
# dependencies = [
#   "garminconnect>=0.3.22",
#   "curl-cffi>=0.17.0",
#   "pydantic>=2.10.0",
# ]
# ///
"""Record real Garmin Connect HTTP cassettes and scrub all PII/secrets.

Runs real HTTP requests against Garmin Connect using ~/.garminconnect tokens,
redacts sensitive values without altering the provider JSON contract shape,
and writes cassettes into worker/tests/cassettes/.
"""

from __future__ import annotations

import argparse
import base64
import getpass
import json
import sys
from pathlib import Path

from garminconnect import Garmin
from garminconnect.client import NATIVE_API_USER_AGENT, NATIVE_X_GARMIN_USER_AGENT
from pydantic import BaseModel, Field

DEFAULT_TOKENSTORE = Path("~/.garminconnect").expanduser()
DEFAULT_CASSETTES_DIR = Path("worker/tests/cassettes")
SCRUBBED_ACTIVITY_IDS = (9000000001, 9000000002, 9000000003)

SENSITIVE_KEY_TOKENS = (
    "token",
    "secret",
    "cookie",
    "email",
    "owner",
    "user",
    "profile",
    "device",
    "serial",
    "latitude",
    "longitude",
    "lat",
    "lon",
    "location",
    "address",
    "name",
    "url",
    "image",
    "avatar",
    "note",
    "description",
    "uuid",
    "jti",
    "sub",
    "hr",
    "vo2",
    "calorie",
    "bodybattery",
)


class TokenBundle(BaseModel):
    di_token: str = Field(min_length=1)
    di_refresh_token: str = Field(min_length=1)
    di_client_id: str = Field(min_length=1)


def scrub_value(
    value: object,
    key: str | None,
    id_map: dict[int, int],
) -> object:
    if isinstance(value, dict):
        return {str(k): scrub_value(v, str(k), id_map) for k, v in value.items()}
    if isinstance(value, list):
        return [scrub_value(item, key, id_map) for item in value]

    lowered = (key or "").lower()

    if lowered == "activityid" and isinstance(value, int):
        return id_map.get(value, SCRUBBED_ACTIVITY_IDS[0])
    if lowered == "activityid" and isinstance(value, str) and value.isdigit():
        return str(id_map.get(int(value), SCRUBBED_ACTIVITY_IDS[0]))

    if lowered in {"activityname"} and isinstance(value, str):
        return "REDACTED_ACTIVITY"

    if lowered == "access_token" and isinstance(value, str):
        return "REDACTED_ACCESS_TOKEN"
    if lowered == "refresh_token" and isinstance(value, str):
        return "REDACTED_REFRESH_TOKEN"

    if any(tok in lowered for tok in SENSITIVE_KEY_TOKENS):
        if isinstance(value, str):
            return "REDACTED"
        if isinstance(value, (int, float)):
            return 0
        return None

    return value


def write_cassette(
    cassettes_dir: Path,
    name: str,
    method: str,
    url: str,
    status: int,
    body: object,
) -> None:
    cassettes_dir.mkdir(parents=True, exist_ok=True)
    payload = {
        "name": name,
        "scrubbed": True,
        "interactions": [
            {
                "request": {"method": method, "url": url},
                "response": {
                    "status": status,
                    "headers": {"content-type": "application/json"},
                    "body": body,
                },
            }
        ],
    }
    target = cassettes_dir / f"{name}.json"
    target.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote real scrubbed cassette: {target}")


def load_or_login(tokenstore: Path, fresh_login: bool) -> Garmin:
    token_file = tokenstore / "garmin_tokens.json"
    if not fresh_login and token_file.exists():
        client = Garmin()
        client.login(str(tokenstore))
        return client

    email = input("Garmin email: ").strip()
    password = getpass.getpass("Garmin password (hidden): ")
    client = Garmin(
        email=email,
        password=password,
        prompt_mfa=lambda: input("MFA code: ").strip(),
    )
    client.login()
    tokenstore.mkdir(parents=True, exist_ok=True)
    client.client.dump(str(tokenstore))
    return client


def main() -> int:
    parser = argparse.ArgumentParser(description="Record real scrubbed Garmin Connect cassettes")
    parser.add_argument("--fresh-login", action="store_true", help="Force interactive login")
    parser.add_argument("--tokenstore", default=str(DEFAULT_TOKENSTORE))
    parser.add_argument("--cassettes-dir", default=str(DEFAULT_CASSETTES_DIR))
    args = parser.parse_args()

    tokenstore = Path(args.tokenstore).expanduser()
    cassettes_dir = Path(args.cassettes_dir)
    client = load_or_login(tokenstore, args.fresh_login)

    # 1. Real GET /activitylist-service/activities/search/activities?start=0&limit=3
    raw_list = client.get_activities(0, 3)
    if not isinstance(raw_list, list) or len(raw_list) == 0:
        raise SystemExit("Expected at least 1 activity from Garmin Connect to record cassettes.")

    id_map: dict[int, int] = {}
    for idx, item in enumerate(raw_list):
        if isinstance(item, dict) and isinstance(item.get("activityId"), int):
            mapped = SCRUBBED_ACTIVITY_IDS[idx] if idx < len(SCRUBBED_ACTIVITY_IDS) else 9000000010 + idx
            id_map[item["activityId"]] = mapped

    scrubbed_list = scrub_value(raw_list, None, id_map)
    write_cassette(
        cassettes_dir,
        "garmin_list_activities",
        "GET",
        "https://connectapi.garmin.com/activitylist-service/activities/search/activities?start=0&limit=3",
        200,
        scrubbed_list,
    )

    # Pick first stair_climbing activity (or first activity) for CIQ + no-op PUT cassette.
    target_activity = next(
        (
            item
            for item in raw_list
            if isinstance(item, dict)
            and isinstance(item.get("activityType"), dict)
            and item["activityType"].get("typeKey") == "stair_climbing"
        ),
        raw_list[0],
    )
    real_id = int(target_activity["activityId"])
    scrubbed_id = id_map[real_id]

    # 2. Real GET /activity-service/activity/{id}/connectIQDisplayInfo
    raw_ciq = client.get_activity_connect_iq_fields(real_id)
    write_cassette(
        cassettes_dir,
        "garmin_ciq_display_info",
        "GET",
        f"https://connectapi.garmin.com/activity-service/activity/{scrubbed_id}/connectIQDisplayInfo",
        200,
        scrub_value(raw_ciq, None, id_map),
    )

    # 3. Real no-op PUT /activity-service/activity/{id} preserving current values
    detail = client.get_activity(str(real_id))
    summary = detail.get("summaryDTO", {}) if isinstance(detail, dict) else {}
    current_floors = summary.get("floorsClimbed") or 40.0
    current_elev = summary.get("elevationGain") or 121.92
    raw_put = client.update_activity(
        real_id,
        {"summaryDTO": {"floorsClimbed": current_floors, "elevationGain": current_elev}},
    )
    write_cassette(
        cassettes_dir,
        "garmin_patch_stair_stepper",
        "PUT",
        f"https://connectapi.garmin.com/activity-service/activity/{scrubbed_id}",
        200,
        scrub_value(raw_put, None, id_map),
    )

    # 4. Real POST https://diauth.garmin.com/di-oauth2-service/oauth/token (refresh)
    bundle = TokenBundle.model_validate_json(client.client.dumps())
    basic = "Basic " + base64.b64encode(f"{bundle.di_client_id}:".encode()).decode()
    resp = client.client._http_post(
        "https://diauth.garmin.com/di-oauth2-service/oauth/token",
        headers={
            "User-Agent": NATIVE_API_USER_AGENT,
            "X-Garmin-User-Agent": NATIVE_X_GARMIN_USER_AGENT,
            "X-Garmin-Paired-App-Version": "10861",
            "X-Garmin-Client-Platform": "Android",
            "X-App-Ver": "10861",
            "X-Lang": "en",
            "X-GCExperience": "GC5",
            "Accept-Language": "en-US,en;q=0.9",
            "Authorization": basic,
            "Accept": "application/json",
            "Content-Type": "application/x-www-form-urlencoded",
            "Cache-Control": "no-cache",
        },
        data={
            "grant_type": "refresh_token",
            "client_id": bundle.di_client_id,
            "refresh_token": bundle.di_refresh_token,
        },
        timeout=30,
    )
    if not resp.ok:
        raise SystemExit(f"DI token refresh failed during recording: HTTP {resp.status_code}")

    raw_refresh = resp.json()
    # Persist rotated tokens locally so ~/.garminconnect remains valid.
    client.client.di_token = raw_refresh["access_token"]
    if raw_refresh.get("refresh_token"):
        client.client.di_refresh_token = raw_refresh["refresh_token"]
    client.client.dump(str(tokenstore))

    write_cassette(
        cassettes_dir,
        "garmin_refresh_di_token",
        "POST",
        "https://diauth.garmin.com/di-oauth2-service/oauth/token",
        resp.status_code,
        scrub_value(raw_refresh, None, id_map),
    )

    print("All 4 real cassettes recorded and scrubbed.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
