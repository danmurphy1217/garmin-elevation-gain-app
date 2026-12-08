# /// script
# requires-python = ">=3.12"
# dependencies = [
#   "pydantic>=2.10.0",
# ]
# ///
"""Idempotent one-command setup for the Cloudflare Worker + KV sync bridge.

Safe to re-run at any time (and works for brand-new Cloudflare accounts):
- Uses `npx --yes wrangler` so first-time users never hang on interactive npx install prompts.
- Reuses existing Wrangler login, existing VERT_KV namespace, existing
  worker/wrangler.local.jsonc, and existing secrets in ~/.garmin/weekly_vert_secrets.json.
- Never modifies tracked worker/wrangler.jsonc (writes gitignored worker/wrangler.local.jsonc).
- Deploys the Worker with a native TTY + WRANGLER_OUTPUT_FILE_PATH before uploading secrets so
  first-time Cloudflare accounts can interactively register a free workers.dev subdomain and
  never hit "Worker not found" on `wrangler secret put`.
- Skips Garmin re-login if garmin_tokens:v1 is already present in remote KV unless --relogin-garmin is passed.
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from enum import StrEnum
from pathlib import Path
from xml.sax.saxutils import escape as xml_escape
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from pydantic import BaseModel, Field, ValidationError

DEFAULT_SECRETS_PATH = Path.home() / ".garmin" / "weekly_vert_secrets.json"
LOCAL_WRANGLER_CONFIG = "wrangler.local.jsonc"
KV_BINDING = "VERT_KV"
KV_TOKEN_KEY = "garmin_tokens:v1"
KV_PLACEHOLDER_ID = "REPLACE_WITH_YOUR_KV_NAMESPACE_ID"
DEFAULT_TIMEZONE = "America/New_York"
WORKER_NAME = "garmin-elevation-worker"
COMPATIBILITY_DATE = "2026-12-01"
CRON_SCHEDULE = "*/20 * * * *"
WRANGLER_CMD_PREFIX = ["npx", "--yes", "wrangler"]
WRANGLER_OUTPUT_FILE_ENV = "WRANGLER_OUTPUT_FILE_PATH"
SYNC_RETRY_ATTEMPTS = 3
SYNC_RETRY_DELAY_SEC = 2.0


class WorkerSecretName(StrEnum):
    API_TOKEN = "API_TOKEN"
    TOKEN_ENCRYPTION_KEY = "TOKEN_ENCRYPTION_KEY"


class WranglerOutputType(StrEnum):
    DEPLOY = "deploy"


class LocalSecrets(BaseModel):
    api_token: str = Field(min_length=16)
    token_encryption_key: str = Field(min_length=32)
    worker_url: str | None = None


class KvNamespaceEntry(BaseModel):
    id: str = Field(min_length=1)
    title: str = Field(min_length=1)


class WranglerDeployEvent(BaseModel):
    type: str
    targets: list[str] = Field(default_factory=list)


def detect_local_timezone() -> str:
    tz_env = os.getenv("TZ")
    if tz_env:
        try:
            ZoneInfo(tz_env)
            return tz_env
        except ZoneInfoNotFoundError:
            pass

    localtime = Path("/etc/localtime")
    if localtime.is_symlink():
        target = str(localtime.resolve())
        marker = "zoneinfo/"
        idx = target.find(marker)
        if idx != -1:
            candidate = target[idx + len(marker) :]
            try:
                ZoneInfo(candidate)
                return candidate
            except ZoneInfoNotFoundError:
                pass
    return DEFAULT_TIMEZONE


def find_existing_vert_kv_id(raw_json: str) -> str | None:
    try:
        parsed = json.loads(raw_json.strip())
    except json.JSONDecodeError:
        return None
    if not isinstance(parsed, list):
        return None
    for item in parsed:
        try:
            entry = KvNamespaceEntry.model_validate(item)
        except ValidationError:
            continue
        if (
            entry.title == KV_BINDING
            or entry.title.endswith(f"-{KV_BINDING}")
            or entry.title.endswith(f"_{KV_BINDING}")
        ):
            return entry.id
    return None


def parse_deployed_worker_url_from_output_file(ndjson_text: str) -> str | None:
    """Parse the deployed workers.dev URL from Wrangler's WRANGLER_OUTPUT_FILE_PATH NDJSON."""
    url: str | None = None
    for raw_line in ndjson_text.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        try:
            event = WranglerDeployEvent.model_validate_json(line)
        except ValidationError:
            continue
        if event.type != WranglerOutputType.DEPLOY.value:
            continue
        for target in event.targets:
            candidate = target.strip().rstrip("/")
            if not candidate:
                continue
            if candidate.lower().endswith(".workers.dev"):
                if not candidate.lower().startswith("https://"):
                    candidate = f"https://{candidate}"
                url = candidate
    return url


def build_local_wrangler_config(kv_namespace_id: str, timezone: str) -> str:
    payload = {
        "name": WORKER_NAME,
        "main": "src/index.ts",
        "compatibility_date": COMPATIBILITY_DATE,
        "vars": {
            "USER_TIMEZONE": timezone,
        },
        "triggers": {
            "crons": [CRON_SCHEDULE],
        },
        "kv_namespaces": [
            {
                "binding": KV_BINDING,
                "id": kv_namespace_id,
            }
        ],
    }
    return json.dumps(payload, indent=2) + "\n"


def read_existing_local_kv_id(config_path: Path) -> str | None:
    if not config_path.exists():
        return None
    text = config_path.read_text(encoding="utf-8")
    match = re.search(r'"id"\s*:\s*"([^"]+)"', text)
    if not match:
        return None
    kv_id = match.group(1).strip()
    if not kv_id or kv_id == KV_PLACEHOLDER_ID:
        return None
    return kv_id


def read_existing_local_timezone(config_path: Path) -> str | None:
    if not config_path.exists():
        return None
    text = config_path.read_text(encoding="utf-8")
    match = re.search(r'"USER_TIMEZONE"\s*:\s*"([^"]+)"', text)
    return match.group(1).strip() if match else None


def load_or_create_secrets(secrets_path: Path, rotate_api_token: bool) -> LocalSecrets:
    if secrets_path.exists():
        loaded = LocalSecrets.model_validate_json(secrets_path.read_text(encoding="utf-8"))
        if rotate_api_token:
            loaded.api_token = secrets.token_hex(32)
            save_secrets(secrets_path, loaded)
        return loaded

    fresh = LocalSecrets(
        api_token=secrets.token_hex(32),
        token_encryption_key=base64.b64encode(secrets.token_bytes(32)).decode("ascii"),
    )
    save_secrets(secrets_path, fresh)
    return fresh


def save_secrets(secrets_path: Path, model: LocalSecrets) -> None:
    secrets_path.parent.mkdir(parents=True, exist_ok=True)
    fd = os.open(secrets_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        handle.write(model.model_dump_json(indent=2) + "\n")


def require_binary(name: str, install_hint: str) -> None:
    if shutil.which(name) is None:
        raise RuntimeError(f"Required tool '{name}' not found on PATH. {install_hint}")


def ensure_npm_dependencies(worker_dir: Path) -> None:
    if (worker_dir / "node_modules").is_dir():
        print("[1/7] worker/node_modules already present — skipping npm install.")
        return
    print("[1/7] Installing Worker npm dependencies...")
    subprocess.run(["npm", "install"], cwd=worker_dir, check=True)


def ensure_wrangler_login(worker_dir: Path) -> None:
    check = subprocess.run(
        [*WRANGLER_CMD_PREFIX, "whoami"],
        cwd=worker_dir,
        check=False,
        capture_output=True,
        text=True,
    )
    if check.returncode == 0 and "not authenticated" not in (check.stdout + check.stderr).lower():
        print("[2/7] Already authenticated with Cloudflare Wrangler.")
        return
    print(
        "[2/7] Opening browser for Cloudflare login "
        "(click 'Sign up' if you need a free $0/mo account — no credit card required)..."
    )
    subprocess.run([*WRANGLER_CMD_PREFIX, "login"], cwd=worker_dir, check=True)


def list_remote_vert_kv_id(worker_dir: Path) -> str | None:
    listed = subprocess.run(
        [*WRANGLER_CMD_PREFIX, "kv", "namespace", "list"],
        cwd=worker_dir,
        check=False,
        capture_output=True,
        text=True,
    )
    if listed.returncode != 0:
        return None
    return find_existing_vert_kv_id(listed.stdout)


def ensure_local_wrangler_config(worker_dir: Path, timezone_arg: str | None, non_interactive: bool) -> Path:
    local_cfg = worker_dir / LOCAL_WRANGLER_CONFIG
    existing_kv_id = read_existing_local_kv_id(local_cfg)
    existing_tz = read_existing_local_timezone(local_cfg)

    default_tz = timezone_arg or existing_tz or detect_local_timezone()
    if timezone_arg or non_interactive:
        timezone = default_tz
    else:
        entered = input(f"[3/7] IANA timezone for Mon–Sun weeks [{default_tz}]: ").strip()
        timezone = entered or default_tz

    try:
        ZoneInfo(timezone)
    except ZoneInfoNotFoundError as exc:
        raise RuntimeError(f"Invalid IANA timezone '{timezone}' (example: America/New_York).") from exc

    kv_id = existing_kv_id
    if kv_id is not None:
        print(f"[3/7] Reusing existing KV namespace ID from {LOCAL_WRANGLER_CONFIG}.")
    else:
        kv_id = list_remote_vert_kv_id(worker_dir)
        if kv_id is not None:
            print(f"[3/7] Reusing existing Cloudflare KV namespace '{KV_BINDING}'.")
        else:
            print(f"[3/7] Creating Cloudflare KV namespace '{KV_BINDING}'...")
            # Run with native TTY and --update-config false so interactive account selection
            # works cleanly while tracked worker/wrangler.jsonc is never modified.
            subprocess.run(
                [*WRANGLER_CMD_PREFIX, "kv", "namespace", "create", KV_BINDING, "--update-config", "false"],
                cwd=worker_dir,
                check=True,
            )
            kv_id = list_remote_vert_kv_id(worker_dir)
            if kv_id is None:
                raise RuntimeError(
                    f"Created KV namespace '{KV_BINDING}', but could not locate it via `wrangler kv namespace list`."
                )

    local_cfg.write_text(build_local_wrangler_config(kv_id, timezone), encoding="utf-8")
    return local_cfg


def deploy_worker(worker_dir: Path) -> str:
    print(
        "[4/7] Deploying Cloudflare Worker "
        "(first-time accounts will be prompted to pick a free workers.dev subdomain)..."
    )
    fd, output_file = tempfile.mkstemp(prefix="wrangler_deploy_", suffix=".ndjson")
    os.close(fd)
    output_path = Path(output_file)
    try:
        env = dict(os.environ)
        env[WRANGLER_OUTPUT_FILE_ENV] = str(output_path)
        # Keep stdin/stdout/stderr attached directly to the user's terminal (real TTY)
        # so Wrangler's interactive workers.dev subdomain registration prompt works natively.
        subprocess.run(
            [*WRANGLER_CMD_PREFIX, "deploy", "--config", LOCAL_WRANGLER_CONFIG],
            cwd=worker_dir,
            env=env,
            check=True,
        )
        ndjson_text = output_path.read_text(encoding="utf-8")
    finally:
        output_path.unlink(missing_ok=True)

    url = parse_deployed_worker_url_from_output_file(ndjson_text)
    if url is None:
        raise RuntimeError(
            "Worker deployed, but could not detect a workers.dev URL from Wrangler output. "
            "Confirm your Cloudflare account has a workers.dev subdomain registered and re-run."
        )
    print(f"      Deployed: {url}")
    return url


def upload_worker_secrets(worker_dir: Path, model: LocalSecrets) -> None:
    print("[5/7] Syncing API_TOKEN and TOKEN_ENCRYPTION_KEY secrets to Cloudflare...")
    secret_pairs: list[tuple[WorkerSecretName, str]] = [
        (WorkerSecretName.API_TOKEN, model.api_token),
        (WorkerSecretName.TOKEN_ENCRYPTION_KEY, model.token_encryption_key),
    ]
    for name, value in secret_pairs:
        subprocess.run(
            [*WRANGLER_CMD_PREFIX, "secret", "put", name.value, "--config", LOCAL_WRANGLER_CONFIG],
            cwd=worker_dir,
            input=value + "\n",
            text=True,
            capture_output=True,
            check=True,
        )


def remote_kv_has_garmin_tokens(worker_dir: Path) -> bool:
    proc = subprocess.run(
        [
            *WRANGLER_CMD_PREFIX,
            "kv",
            "key",
            "get",
            KV_TOKEN_KEY,
            "--binding",
            KV_BINDING,
            "--remote",
            "--config",
            LOCAL_WRANGLER_CONFIG,
        ],
        cwd=worker_dir,
        check=False,
        capture_output=True,
        text=True,
    )
    return proc.returncode == 0 and len(proc.stdout.strip()) > 0


def ensure_garmin_tokens_seeded(
    repo_root: Path,
    worker_dir: Path,
    model: LocalSecrets,
    force_relogin: bool,
) -> None:
    if not force_relogin and remote_kv_has_garmin_tokens(worker_dir):
        print(f"[6/7] Remote KV already contains '{KV_TOKEN_KEY}' — skipping Garmin login.")
        return

    print("[6/7] Seeding encrypted Garmin DI OAuth tokens into Cloudflare KV...")
    env = dict(os.environ)
    env[WorkerSecretName.TOKEN_ENCRYPTION_KEY.value] = model.token_encryption_key
    cmd = [
        "uv",
        "run",
        str(repo_root / "scripts" / "bootstrap_kv_tokens.py"),
        "--worker-dir",
        str(worker_dir),
        "--wrangler-config",
        LOCAL_WRANGLER_CONFIG,
    ]
    if force_relogin:
        cmd.append("--fresh-login")
    subprocess.run(cmd, cwd=repo_root, env=env, check=True)


def _request_json_with_retry(
    request: urllib.request.Request,
    timeout: float,
    attempts: int = SYNC_RETRY_ATTEMPTS,
    delay_sec: float = SYNC_RETRY_DELAY_SEC,
) -> tuple[int, dict[str, object]]:
    last_exc: Exception | None = None
    for attempt in range(1, attempts + 1):
        try:
            with urllib.request.urlopen(request, timeout=timeout) as resp:
                body = json.loads(resp.read().decode("utf-8"))
                return resp.status, body
        except urllib.error.HTTPError as exc:
            # Never retry authentication/client errors (except 404 during brand-new subdomain propagation).
            if exc.code not in (404, 429) and exc.code < 500:
                raise
            last_exc = exc
        except urllib.error.URLError as exc:
            last_exc = exc
        if attempt < attempts:
            time.sleep(delay_sec)
    assert last_exc is not None
    raise last_exc


def verify_live_sync(worker_url: str, api_token: str) -> None:
    print("[7/7] Triggering sync and verifying GET /v1/weekly-vert...")
    headers = {
        "Authorization": f"Bearer {api_token}",
        "Accept": "application/json",
        "User-Agent": "GarminElevationSetup/1.0",
    }
    sync_req = urllib.request.Request(f"{worker_url}/v1/sync", method="POST", headers=headers)
    sync_status, sync_body = _request_json_with_retry(sync_req, timeout=30)
    print(
        f"      POST /v1/sync -> {sync_status} "
        f"(fetched={sync_body.get('activities_fetched')}, patched={sync_body.get('patched_count')})"
    )

    vert_req = urllib.request.Request(f"{worker_url}/v1/weekly-vert", method="GET", headers=headers)
    vert_status, vert_body = _request_json_with_retry(vert_req, timeout=15)
    cw_raw = vert_body.get("current_week")
    cw = cw_raw if isinstance(cw_raw, dict) else {}
    print(
        f"      GET /v1/weekly-vert -> {vert_status} "
        f"(week={cw.get('start_date')}..{cw.get('end_date')}, total_m={cw.get('total_m')})"
    )


def write_local_watch_properties(repo_root: Path, worker_url: str, api_token: str) -> None:
    props_path = repo_root / "watch" / "resources-local" / "settings" / "properties.xml"
    jungle_path = repo_root / "watch" / "local.jungle"
    props_path.parent.mkdir(parents=True, exist_ok=True)
    safe_url = xml_escape(f"{worker_url}/v1/weekly-vert")
    safe_token = xml_escape(api_token)
    xml = (
        "<properties>\n"
        f'    <property id="api_url" type="string">{safe_url}</property>\n'
        f'    <property id="api_token" type="string">{safe_token}</property>\n'
        "</properties>\n"
    )
    fd = os.open(props_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        handle.write(xml)
    jungle_path.write_text("base.resourcePath = resources;resources-local\n", encoding="utf-8")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Idempotent one-command setup for the Garmin Elevation Cloudflare Worker."
    )
    parser.add_argument(
        "--timezone",
        default=None,
        help="IANA timezone for Mon–Sun weekly grouping (default: auto-detected local timezone)",
    )
    parser.add_argument(
        "--secrets-file",
        default=str(DEFAULT_SECRETS_PATH),
        help=f"Local 0600 JSON file storing API_TOKEN & TOKEN_ENCRYPTION_KEY (default: {DEFAULT_SECRETS_PATH})",
    )
    parser.add_argument(
        "--rotate-api-token",
        action="store_true",
        help="Rotate API_TOKEN (leaves TOKEN_ENCRYPTION_KEY untouched)",
    )
    parser.add_argument(
        "--relogin-garmin",
        action="store_true",
        help="Force a fresh Garmin login and overwrite remote KV tokens",
    )
    parser.add_argument(
        "--write-watch-local-props",
        action="store_true",
        help="Also write gitignored watch/resources-local/settings/properties.xml & watch/local.jungle for USB sideloading",
    )
    parser.add_argument(
        "--non-interactive",
        action="store_true",
        help="Use detected defaults without prompting for timezone",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    repo_root = Path(__file__).resolve().parent.parent
    worker_dir = repo_root / "worker"
    secrets_path = Path(args.secrets_file).expanduser()

    require_binary("npm", "Install Node.js 20+ from https://nodejs.org/")
    require_binary("npx", "Install Node.js 20+ from https://nodejs.org/")
    require_binary("uv", "Install uv from https://docs.astral.sh/uv/")

    ensure_npm_dependencies(worker_dir)
    ensure_wrangler_login(worker_dir)
    ensure_local_wrangler_config(worker_dir, args.timezone, args.non_interactive)

    # Deploy first so first-time Cloudflare accounts create the Worker + workers.dev subdomain
    # before attaching secrets via `wrangler secret put`.
    worker_url = deploy_worker(worker_dir)
    local_secrets = load_or_create_secrets(secrets_path, rotate_api_token=args.rotate_api_token)
    upload_worker_secrets(worker_dir, local_secrets)
    local_secrets.worker_url = worker_url
    save_secrets(secrets_path, local_secrets)

    ensure_garmin_tokens_seeded(repo_root, worker_dir, local_secrets, force_relogin=args.relogin_garmin)
    verify_live_sync(worker_url, local_secrets.api_token)

    if args.write_watch_local_props:
        write_local_watch_properties(repo_root, worker_url, local_secrets.api_token)
        print("Wrote gitignored watch/resources-local/settings/properties.xml & watch/local.jungle.")

    print("\nSetup complete! Paste these into Connect IQ Mobile -> Weekly Elevation -> Settings:")
    print(f"  Worker API URL:   {worker_url}/v1/weekly-vert")
    print(f"  API Bearer Token: saved locally at {secrets_path} (key: 'api_token')")
    print(
        '  Tip (macOS):      python3 -c "import json,subprocess; '
        f"subprocess.run(['pbcopy'], input=json.load(open('{secrets_path}'))['api_token'].encode())\""
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
