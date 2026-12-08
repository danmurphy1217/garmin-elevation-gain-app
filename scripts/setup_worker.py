# /// script
# requires-python = ">=3.12"
# dependencies = [
#   "pydantic>=2.10.0",
# ]
# ///
"""Idempotent one-command setup for the Cloudflare Worker + KV sync bridge.

Safe to re-run at any time:
- Reuses existing Wrangler login, existing VERT_KV namespace, existing
  worker/wrangler.local.jsonc, and existing secrets in ~/.garmin/weekly_vert_secrets.json.
- Never modifies tracked worker/wrangler.jsonc (writes gitignored worker/wrangler.local.jsonc).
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
import urllib.request
from enum import StrEnum
from pathlib import Path
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from pydantic import BaseModel, Field

DEFAULT_SECRETS_PATH = Path.home() / ".garmin" / "weekly_vert_secrets.json"
LOCAL_WRANGLER_CONFIG = "wrangler.local.jsonc"
KV_BINDING = "VERT_KV"
KV_TOKEN_KEY = "garmin_tokens:v1"
KV_PLACEHOLDER_ID = "REPLACE_WITH_YOUR_KV_NAMESPACE_ID"
DEFAULT_TIMEZONE = "America/New_York"
WORKER_NAME = "garmin-elevation-worker"
COMPATIBILITY_DATE = "2026-12-01"
CRON_SCHEDULE = "*/20 * * * *"


class WorkerSecretName(StrEnum):
    API_TOKEN = "API_TOKEN"
    TOKEN_ENCRYPTION_KEY = "TOKEN_ENCRYPTION_KEY"


class LocalSecrets(BaseModel):
    api_token: str = Field(min_length=16)
    token_encryption_key: str = Field(min_length=32)
    worker_url: str | None = None


class KvNamespaceEntry(BaseModel):
    id: str = Field(min_length=1)
    title: str = Field(min_length=1)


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


def parse_kv_namespace_id_from_create_output(output: str) -> str | None:
    match = re.search(r'"id"\s*:\s*"([a-f0-9]{16,64})"', output, re.IGNORECASE)
    if match:
        return match.group(1)
    match_alt = re.search(r"id\s*=\s*\"([a-f0-9]{16,64})\"", output, re.IGNORECASE)
    if match_alt:
        return match_alt.group(1)
    return None


def find_existing_vert_kv_id(raw_json: str) -> str | None:
    try:
        parsed = json.loads(raw_json)
    except json.JSONDecodeError:
        return None
    if not isinstance(parsed, list):
        return None
    for item in parsed:
        try:
            entry = KvNamespaceEntry.model_validate(item)
        except Exception:
            continue
        if entry.title == KV_BINDING or entry.title.endswith(f"-{KV_BINDING}") or entry.title.endswith(f"_{KV_BINDING}"):
            return entry.id
    return None


def parse_deployed_worker_url(output: str) -> str | None:
    match = re.search(r"https://[a-z0-9.-]+\.workers\.dev", output, re.IGNORECASE)
    return match.group(0) if match else None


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
        ["npx", "wrangler", "whoami"],
        cwd=worker_dir,
        capture_output=True,
        text=True,
    )
    if check.returncode == 0 and "not authenticated" not in (check.stdout + check.stderr).lower():
        print("[2/7] Already authenticated with Cloudflare Wrangler.")
        return
    print("[2/7] Opening browser for Cloudflare Wrangler login...")
    subprocess.run(["npx", "wrangler", "login"], cwd=worker_dir, check=True)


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
        listed = subprocess.run(
            ["npx", "wrangler", "kv", "namespace", "list"],
            cwd=worker_dir,
            capture_output=True,
            text=True,
        )
        if listed.returncode == 0:
            kv_id = find_existing_vert_kv_id(listed.stdout)
        if kv_id is not None:
            print(f"[3/7] Reusing existing Cloudflare KV namespace '{KV_BINDING}'.")
        else:
            print(f"[3/7] Creating Cloudflare KV namespace '{KV_BINDING}'...")
            created = subprocess.run(
                ["npx", "wrangler", "kv", "namespace", "create", KV_BINDING],
                cwd=worker_dir,
                capture_output=True,
                text=True,
                check=True,
            )
            kv_id = parse_kv_namespace_id_from_create_output(created.stdout + "\n" + created.stderr)
            if kv_id is None:
                raise RuntimeError(
                    f"Could not parse KV namespace ID from wrangler output:\n{created.stdout}\n{created.stderr}"
                )

    local_cfg.write_text(build_local_wrangler_config(kv_id, timezone), encoding="utf-8")
    return local_cfg


def upload_worker_secrets(worker_dir: Path, model: LocalSecrets) -> None:
    print("[4/7] Syncing API_TOKEN and TOKEN_ENCRYPTION_KEY secrets to Cloudflare...")
    secret_pairs: list[tuple[WorkerSecretName, str]] = [
        (WorkerSecretName.API_TOKEN, model.api_token),
        (WorkerSecretName.TOKEN_ENCRYPTION_KEY, model.token_encryption_key),
    ]
    for name, value in secret_pairs:
        subprocess.run(
            ["npx", "wrangler", "secret", "put", name.value, "--config", LOCAL_WRANGLER_CONFIG],
            cwd=worker_dir,
            input=value + "\n",
            text=True,
            capture_output=True,
            check=True,
        )


def deploy_worker(worker_dir: Path) -> str:
    print("[5/7] Deploying Cloudflare Worker...")
    proc = subprocess.run(
        ["npx", "wrangler", "deploy", "--config", LOCAL_WRANGLER_CONFIG],
        cwd=worker_dir,
        capture_output=True,
        text=True,
        check=True,
    )
    url = parse_deployed_worker_url(proc.stdout + "\n" + proc.stderr)
    if url is None:
        raise RuntimeError(f"Worker deployed, but could not detect workers.dev URL:\n{proc.stdout}")
    print(f"      Deployed: {url}")
    return url


def remote_kv_has_garmin_tokens(worker_dir: Path) -> bool:
    proc = subprocess.run(
        [
            "npx",
            "wrangler",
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


def verify_live_sync(worker_url: str, api_token: str) -> None:
    print("[7/7] Triggering sync and verifying GET /v1/weekly-vert...")
    headers = {
        "Authorization": f"Bearer {api_token}",
        "Accept": "application/json",
        "User-Agent": "GarminElevationSetup/1.0",
    }
    sync_req = urllib.request.Request(f"{worker_url}/v1/sync", method="POST", headers=headers)
    with urllib.request.urlopen(sync_req, timeout=30) as sync_resp:
        sync_body = json.loads(sync_resp.read().decode("utf-8"))
        print(
            f"      POST /v1/sync -> {sync_resp.status} "
            f"(fetched={sync_body.get('activities_fetched')}, patched={sync_body.get('patched_count')})"
        )

    vert_req = urllib.request.Request(f"{worker_url}/v1/weekly-vert", method="GET", headers=headers)
    with urllib.request.urlopen(vert_req, timeout=15) as vert_resp:
        vert_body = json.loads(vert_resp.read().decode("utf-8"))
        cw = vert_body.get("current_week", {})
        print(
            f"      GET /v1/weekly-vert -> {vert_resp.status} "
            f"(week={cw.get('start_date')}..{cw.get('end_date')}, total_m={cw.get('total_m')})"
        )


def write_local_watch_properties(repo_root: Path, worker_url: str, api_token: str) -> None:
    props_path = repo_root / "watch" / "resources-local" / "settings" / "properties.xml"
    jungle_path = repo_root / "watch" / "local.jungle"
    props_path.parent.mkdir(parents=True, exist_ok=True)
    xml = (
        "<properties>\n"
        f'    <property id="api_url" type="string">{worker_url}/v1/weekly-vert</property>\n'
        f'    <property id="api_token" type="string">{api_token}</property>\n'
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


def main() -> int:
    args = build_parser().parse_args()
    repo_root = Path(__file__).resolve().parent.parent
    worker_dir = repo_root / "worker"
    secrets_path = Path(args.secrets_file).expanduser()

    require_binary("npm", "Install Node.js 20+ from https://nodejs.org/")
    require_binary("npx", "Install Node.js 20+ from https://nodejs.org/")
    require_binary("uv", "Install uv from https://docs.astral.sh/uv/")

    ensure_npm_dependencies(worker_dir)
    ensure_wrangler_login(worker_dir)
    ensure_local_wrangler_config(worker_dir, args.timezone, args.non_interactive)

    local_secrets = load_or_create_secrets(secrets_path, rotate_api_token=args.rotate_api_token)
    upload_worker_secrets(worker_dir, local_secrets)
    worker_url = deploy_worker(worker_dir)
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
    print("  Tip (macOS):      python3 -c \"import json,subprocess; subprocess.run(['pbcopy'], input=json.load(open('" + str(secrets_path) + "'))['api_token'].encode())\"")
    return 0


if __name__ == "__main__":
    sys.exit(main())
