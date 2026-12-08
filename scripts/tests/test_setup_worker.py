"""Unit tests for pure helpers and idempotency in scripts/setup_worker.py."""

from __future__ import annotations

import importlib.util
from pathlib import Path

MODULE_PATH = Path(__file__).resolve().parent.parent / "setup_worker.py"
SPEC = importlib.util.spec_from_file_location("setup_worker", MODULE_PATH)
assert SPEC is not None and SPEC.loader is not None
setup_worker = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(setup_worker)


def test_parse_kv_namespace_id_from_create_output() -> None:
    json_out = '{\n  "binding": "VERT_KV",\n  "id": "abcdef0123456789abcdef0123456789"\n}'
    assert setup_worker.parse_kv_namespace_id_from_create_output(json_out) == "abcdef0123456789abcdef0123456789"
    toml_out = 'kv_namespaces = [\n  { binding = "VERT_KV", id = "1234567890abcdef1234567890abcdef" }\n]'
    assert setup_worker.parse_kv_namespace_id_from_create_output(toml_out) == "1234567890abcdef1234567890abcdef"
    assert setup_worker.parse_kv_namespace_id_from_create_output("no id here") is None


def test_find_existing_vert_kv_id() -> None:
    raw = '[{"id":"aaa111","title":"other-kv"},{"id":"bbb222","title":"garmin-elevation-worker-VERT_KV"}]'
    assert setup_worker.find_existing_vert_kv_id(raw) == "bbb222"
    assert setup_worker.find_existing_vert_kv_id("[]") is None
    assert setup_worker.find_existing_vert_kv_id("not-json") is None


def test_parse_deployed_worker_url() -> None:
    out = "Uploaded garmin-elevation-worker (1.2 sec)\nPublished garmin-elevation-worker\n  https://garmin-elevation-worker.example-user.workers.dev\n"
    assert setup_worker.parse_deployed_worker_url(out) == "https://garmin-elevation-worker.example-user.workers.dev"
    assert setup_worker.parse_deployed_worker_url("nothing") is None


def test_local_wrangler_config_round_trip(tmp_path: Path) -> None:
    cfg = tmp_path / "wrangler.local.jsonc"
    cfg.write_text(setup_worker.build_local_wrangler_config("deadbeef12345678", "America/Denver"), encoding="utf-8")
    assert setup_worker.read_existing_local_kv_id(cfg) == "deadbeef12345678"
    assert setup_worker.read_existing_local_timezone(cfg) == "America/Denver"

    placeholder = tmp_path / "wrangler.placeholder.jsonc"
    placeholder.write_text(
        setup_worker.build_local_wrangler_config(setup_worker.KV_PLACEHOLDER_ID, "America/New_York"),
        encoding="utf-8",
    )
    assert setup_worker.read_existing_local_kv_id(placeholder) is None


def test_load_or_create_secrets_is_idempotent(tmp_path: Path) -> None:
    secrets_file = tmp_path / "secrets.json"
    first = setup_worker.load_or_create_secrets(secrets_file, rotate_api_token=False)
    second = setup_worker.load_or_create_secrets(secrets_file, rotate_api_token=False)
    assert first.api_token == second.api_token
    assert first.token_encryption_key == second.token_encryption_key

    rotated = setup_worker.load_or_create_secrets(secrets_file, rotate_api_token=True)
    assert rotated.api_token != first.api_token
    assert rotated.token_encryption_key == first.token_encryption_key
