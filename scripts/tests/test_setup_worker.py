"""Unit tests for pure helpers, first-time Cloudflare flow, retry behavior, and idempotency in scripts/setup_worker.py."""

from __future__ import annotations

import importlib.util
import io
import json
import stat
import subprocess
import urllib.error
import urllib.request
from email.message import Message
from pathlib import Path
from typing import Any, Self

import pytest

MODULE_PATH = Path(__file__).resolve().parent.parent / "setup_worker.py"
SPEC = importlib.util.spec_from_file_location("setup_worker", MODULE_PATH)
assert SPEC is not None and SPEC.loader is not None
setup_worker = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(setup_worker)


def test_find_existing_vert_kv_id() -> None:
    raw_v4 = '[{"id":"aaa111","title":"other-kv"},{"id":"ccc333","title":"VERT_KV"}]'
    assert setup_worker.find_existing_vert_kv_id(raw_v4) == "ccc333"

    raw_v3 = '[{"id":"aaa111","title":"other-kv"},{"id":"bbb222","title":"garmin-elevation-worker-VERT_KV"}]'
    assert setup_worker.find_existing_vert_kv_id(raw_v3) == "bbb222"

    assert setup_worker.find_existing_vert_kv_id("[]") is None
    assert setup_worker.find_existing_vert_kv_id("not-json") is None


def test_parse_deployed_worker_url_from_output_file() -> None:
    ndjson = "\n".join(
        [
            "not valid json line",
            json.dumps({"type": "autoconfig", "version": 1}),
            json.dumps(
                {
                    "type": "deploy",
                    "version": 1,
                    "worker_name": "garmin-elevation-worker",
                    "targets": ["https://garmin-elevation-worker.example-user.workers.dev/"],
                }
            ),
        ]
    )
    assert (
        setup_worker.parse_deployed_worker_url_from_output_file(ndjson)
        == "https://garmin-elevation-worker.example-user.workers.dev"
    )

    bare_host_ndjson = json.dumps(
        {
            "type": "deploy",
            "version": 1,
            "targets": ["garmin-elevation-worker.bare-user.workers.dev"],
        }
    )
    assert (
        setup_worker.parse_deployed_worker_url_from_output_file(bare_host_ndjson)
        == "https://garmin-elevation-worker.bare-user.workers.dev"
    )
    assert setup_worker.parse_deployed_worker_url_from_output_file("") is None
    assert setup_worker.parse_deployed_worker_url_from_output_file('{"type":"deploy","targets":[]}') is None


def test_local_wrangler_config_round_trip(tmp_path: Path) -> None:
    cfg = tmp_path / "wrangler.local.jsonc"
    rendered = setup_worker.build_local_wrangler_config("deadbeef12345678", "America/Denver")
    assert '"*/5 * * * *"' in rendered
    cfg.write_text(rendered, encoding="utf-8")
    assert setup_worker.read_existing_local_kv_id(cfg) == "deadbeef12345678"
    assert setup_worker.read_existing_local_timezone(cfg) == "America/Denver"

    placeholder = tmp_path / "wrangler.placeholder.jsonc"
    placeholder.write_text(
        setup_worker.build_local_wrangler_config(setup_worker.KV_PLACEHOLDER_ID, "America/New_York"),
        encoding="utf-8",
    )
    assert setup_worker.read_existing_local_kv_id(placeholder) is None


def test_load_or_create_secrets_is_idempotent_with_0600_mode(tmp_path: Path) -> None:
    secrets_file = tmp_path / "secrets.json"
    first = setup_worker.load_or_create_secrets(secrets_file, rotate_api_token=False)
    mode = stat.S_IMODE(secrets_file.stat().st_mode)
    assert mode == 0o600

    second = setup_worker.load_or_create_secrets(secrets_file, rotate_api_token=False)
    assert first.api_token == second.api_token
    assert first.token_encryption_key == second.token_encryption_key

    rotated = setup_worker.load_or_create_secrets(secrets_file, rotate_api_token=True)
    assert rotated.api_token != first.api_token
    assert rotated.token_encryption_key == first.token_encryption_key


def test_write_local_watch_properties_escapes_xml_and_sets_0600(tmp_path: Path) -> None:
    setup_worker.write_local_watch_properties(tmp_path, "https://example.workers.dev", "tok&<123>")
    props = tmp_path / "watch" / "resources-local" / "settings" / "properties.xml"
    jungle = tmp_path / "watch" / "local.jungle"
    assert props.exists()
    assert jungle.read_text(encoding="utf-8") == "base.resourcePath = resources;resources-local\n"
    assert stat.S_IMODE(props.stat().st_mode) == 0o600
    xml_text = props.read_text(encoding="utf-8")
    assert "https://example.workers.dev/v1/weekly-vert" in xml_text
    assert "tok&amp;&lt;123&gt;" in xml_text


def test_request_json_with_retry_retries_transient_errors_and_fails_fast_on_401(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    class FakeResponse:
        def __init__(self, status: int, payload: dict[str, object]) -> None:
            self.status = status
            self._payload = json.dumps(payload).encode("utf-8")

        def read(self) -> bytes:
            return self._payload

        def __enter__(self) -> Self:
            return self

        def __exit__(self, *args: object) -> None:
            return None

    calls = {"count": 0}

    def fake_urlopen_transient(req: urllib.request.Request, timeout: float) -> FakeResponse:
        calls["count"] += 1
        if calls["count"] == 1:
            raise urllib.error.URLError("DNS propagating")
        if calls["count"] == 2:
            raise urllib.error.HTTPError(req.full_url, 404, "Not Found", Message(), io.BytesIO(b""))
        return FakeResponse(200, {"ok": True})

    monkeypatch.setattr(setup_worker.urllib.request, "urlopen", fake_urlopen_transient)
    monkeypatch.setattr(setup_worker.time, "sleep", lambda _: None)

    req = urllib.request.Request("https://example.workers.dev/v1/sync", method="POST")
    status, body = setup_worker._request_json_with_retry(req, timeout=5, attempts=3, delay_sec=0)
    assert status == 200
    assert body == {"ok": True}
    assert calls["count"] == 3

    auth_calls = {"count": 0}

    def fake_urlopen_401(req: urllib.request.Request, timeout: float) -> FakeResponse:
        auth_calls["count"] += 1
        raise urllib.error.HTTPError(req.full_url, 401, "Unauthorized", Message(), io.BytesIO(b""))

    monkeypatch.setattr(setup_worker.urllib.request, "urlopen", fake_urlopen_401)
    with pytest.raises(urllib.error.HTTPError) as exc_info:
        setup_worker._request_json_with_retry(req, timeout=5, attempts=3, delay_sec=0)
    assert exc_info.value.code == 401
    assert auth_calls["count"] == 1


def test_first_time_cloudflare_flow_and_idempotent_rerun(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    fake_repo = tmp_path / "repo"
    worker_dir = fake_repo / "worker"
    worker_dir.mkdir(parents=True)
    tracked_wrangler = worker_dir / "wrangler.jsonc"
    tracked_wrangler.write_text('{"id": "REPLACE_WITH_YOUR_KV_NAMESPACE_ID"}\n', encoding="utf-8")
    secrets_file = tmp_path / "secrets.json"

    events: list[str] = []
    state = {"logged_in": False, "kv_created": False, "tokens_seeded": False}
    seen_output_files: list[Path] = []

    monkeypatch.setattr(setup_worker, "require_binary", lambda name, hint: None)

    def fake_run(cmd: list[str], cwd: Path | None = None, **kwargs: Any) -> subprocess.CompletedProcess[str]:
        if cmd[:2] == ["npm", "install"]:
            events.append("npm_install")
            (worker_dir / "node_modules").mkdir(exist_ok=True)
            return subprocess.CompletedProcess(cmd, 0, "", "")

        # Every Wrangler command MUST pass `npx --yes wrangler` so first-time users never hang on npx install prompt.
        if cmd[0] == "npx":
            assert cmd[:3] == ["npx", "--yes", "wrangler"]

        if cmd[:4] == ["npx", "--yes", "wrangler", "whoami"]:
            if state["logged_in"]:
                return subprocess.CompletedProcess(cmd, 0, "You are logged in", "")
            return subprocess.CompletedProcess(cmd, 1, "You are not authenticated", "")

        if cmd[:4] == ["npx", "--yes", "wrangler", "login"]:
            assert not kwargs.get("capture_output")
            events.append("wrangler_login")
            state["logged_in"] = True
            return subprocess.CompletedProcess(cmd, 0, "", "")

        if cmd[:6] == ["npx", "--yes", "wrangler", "kv", "namespace", "list"]:
            if state["kv_created"]:
                return subprocess.CompletedProcess(
                    cmd,
                    0,
                    json.dumps([{"id": "abcdef0123456789abcdef0123456789", "title": "VERT_KV"}]),
                    "",
                )
            return subprocess.CompletedProcess(cmd, 0, "[]", "")

        if cmd[:6] == ["npx", "--yes", "wrangler", "kv", "namespace", "create"]:
            # Must keep native TTY and pass --update-config false so tracked wrangler.jsonc is untouched.
            assert not kwargs.get("capture_output")
            assert "--update-config" in cmd and "false" in cmd
            events.append("kv_create")
            state["kv_created"] = True
            return subprocess.CompletedProcess(cmd, 0, "", "")

        if cmd[:4] == ["npx", "--yes", "wrangler", "deploy"]:
            # Must keep native TTY (no capture_output) and supply WRANGLER_OUTPUT_FILE_PATH.
            assert not kwargs.get("capture_output")
            env = kwargs.get("env")
            assert isinstance(env, dict)
            out_path = Path(env[setup_worker.WRANGLER_OUTPUT_FILE_ENV])
            seen_output_files.append(out_path)
            out_path.write_text(
                json.dumps(
                    {
                        "type": "deploy",
                        "version": 1,
                        "worker_name": "garmin-elevation-worker",
                        "targets": ["https://garmin-elevation-worker.new-user.workers.dev"],
                    }
                )
                + "\n",
                encoding="utf-8",
            )
            events.append("deploy")
            return subprocess.CompletedProcess(cmd, 0, "", "")

        if cmd[:5] == ["npx", "--yes", "wrangler", "secret", "put"]:
            events.append(f"secret_put:{cmd[5]}")
            return subprocess.CompletedProcess(cmd, 0, "", "")

        if cmd[:6] == ["npx", "--yes", "wrangler", "kv", "key", "get"]:
            if state["tokens_seeded"]:
                return subprocess.CompletedProcess(cmd, 0, '{"v":1}', "")
            return subprocess.CompletedProcess(cmd, 1, "", "key not found")

        if cmd[0] == "uv" and "bootstrap_kv_tokens.py" in cmd[2]:
            events.append("bootstrap_garmin")
            state["tokens_seeded"] = True
            return subprocess.CompletedProcess(cmd, 0, "", "")

        raise AssertionError(f"Unexpected subprocess.run call: {cmd}")

    monkeypatch.setattr(setup_worker.subprocess, "run", fake_run)
    monkeypatch.setattr(setup_worker, "verify_live_sync", lambda url, token: events.append(f"verify:{url}"))

    fake_scripts = fake_repo / "scripts"
    fake_scripts.mkdir(parents=True)
    monkeypatch.setattr(setup_worker, "__file__", str(fake_scripts / "setup_worker.py"))

    # First run (brand-new Cloudflare account): deploy MUST happen before secret_put!
    rc1 = setup_worker.main(
        ["--timezone", "America/New_York", "--secrets-file", str(secrets_file), "--non-interactive"]
    )
    assert rc1 == 0
    assert events.index("deploy") < events.index("secret_put:API_TOKEN")
    assert events.index("deploy") < events.index("secret_put:TOKEN_ENCRYPTION_KEY")
    assert "npm_install" in events
    assert "wrangler_login" in events
    assert "kv_create" in events
    assert "bootstrap_garmin" in events
    assert "verify:https://garmin-elevation-worker.new-user.workers.dev" in events
    # Temp WRANGLER_OUTPUT_FILE_PATH must be cleaned up and tracked wrangler.jsonc untouched.
    assert len(seen_output_files) == 1 and not seen_output_files[0].exists()
    assert tracked_wrangler.read_text(encoding="utf-8") == '{"id": "REPLACE_WITH_YOUR_KV_NAMESPACE_ID"}\n'
    first_secrets = setup_worker.LocalSecrets.model_validate_json(secrets_file.read_text(encoding="utf-8"))

    # Second run (idempotent): skips npm install, wrangler login, kv create, and garmin login!
    events.clear()
    rc2 = setup_worker.main(
        ["--timezone", "America/New_York", "--secrets-file", str(secrets_file), "--non-interactive"]
    )
    assert rc2 == 0
    assert events == [
        "deploy",
        "secret_put:API_TOKEN",
        "secret_put:TOKEN_ENCRYPTION_KEY",
        "verify:https://garmin-elevation-worker.new-user.workers.dev",
    ]
    second_secrets = setup_worker.LocalSecrets.model_validate_json(secrets_file.read_text(encoding="utf-8"))
    assert second_secrets == first_secrets


def test_partial_failure_resume_reuses_kv_and_secrets(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    fake_repo = tmp_path / "repo"
    worker_dir = fake_repo / "worker"
    worker_dir.mkdir(parents=True)
    secrets_file = tmp_path / "secrets.json"

    events: list[str] = []
    state = {"logged_in": False, "kv_created": False, "garmin_attempts": 0, "tokens_seeded": False}

    monkeypatch.setattr(setup_worker, "require_binary", lambda name, hint: None)

    def fake_run(cmd: list[str], cwd: Path | None = None, **kwargs: Any) -> subprocess.CompletedProcess[str]:
        if cmd[:2] == ["npm", "install"]:
            events.append("npm_install")
            (worker_dir / "node_modules").mkdir(exist_ok=True)
            return subprocess.CompletedProcess(cmd, 0, "", "")
        if cmd[:4] == ["npx", "--yes", "wrangler", "whoami"]:
            if state["logged_in"]:
                return subprocess.CompletedProcess(cmd, 0, "You are logged in", "")
            return subprocess.CompletedProcess(cmd, 1, "not authenticated", "")
        if cmd[:4] == ["npx", "--yes", "wrangler", "login"]:
            events.append("wrangler_login")
            state["logged_in"] = True
            return subprocess.CompletedProcess(cmd, 0, "", "")
        if cmd[:6] == ["npx", "--yes", "wrangler", "kv", "namespace", "list"]:
            if state["kv_created"]:
                return subprocess.CompletedProcess(
                    cmd, 0, json.dumps([{"id": "1111222233334444", "title": "VERT_KV"}]), ""
                )
            return subprocess.CompletedProcess(cmd, 0, "[]", "")
        if cmd[:6] == ["npx", "--yes", "wrangler", "kv", "namespace", "create"]:
            events.append("kv_create")
            state["kv_created"] = True
            return subprocess.CompletedProcess(cmd, 0, "", "")
        if cmd[:4] == ["npx", "--yes", "wrangler", "deploy"]:
            out_path = Path(kwargs["env"][setup_worker.WRANGLER_OUTPUT_FILE_ENV])
            out_path.write_text(
                json.dumps({"type": "deploy", "targets": ["https://garmin-elevation-worker.resume.workers.dev"]})
                + "\n",
                encoding="utf-8",
            )
            events.append("deploy")
            return subprocess.CompletedProcess(cmd, 0, "", "")
        if cmd[:5] == ["npx", "--yes", "wrangler", "secret", "put"]:
            events.append(f"secret_put:{cmd[5]}")
            return subprocess.CompletedProcess(cmd, 0, "", "")
        if cmd[:6] == ["npx", "--yes", "wrangler", "kv", "key", "get"]:
            if state["tokens_seeded"]:
                return subprocess.CompletedProcess(cmd, 0, '{"v":1}', "")
            return subprocess.CompletedProcess(cmd, 1, "", "not found")
        if cmd[0] == "uv" and "bootstrap_kv_tokens.py" in cmd[2]:
            state["garmin_attempts"] += 1
            events.append(f"bootstrap_garmin:{state['garmin_attempts']}")
            if state["garmin_attempts"] == 1:
                raise subprocess.CalledProcessError(1, cmd)
            state["tokens_seeded"] = True
            return subprocess.CompletedProcess(cmd, 0, "", "")
        raise AssertionError(f"Unexpected call: {cmd}")

    monkeypatch.setattr(setup_worker.subprocess, "run", fake_run)
    monkeypatch.setattr(setup_worker, "verify_live_sync", lambda url, token: events.append(f"verify:{url}"))
    fake_scripts = fake_repo / "scripts"
    fake_scripts.mkdir(parents=True)
    monkeypatch.setattr(setup_worker, "__file__", str(fake_scripts / "setup_worker.py"))

    # First attempt fails at Step 6 (e.g. mistyped Garmin MFA code)
    with pytest.raises(subprocess.CalledProcessError):
        setup_worker.main(["--timezone", "America/Chicago", "--secrets-file", str(secrets_file), "--non-interactive"])

    saved_after_failure = setup_worker.LocalSecrets.model_validate_json(secrets_file.read_text(encoding="utf-8"))
    events.clear()

    # Re-run resumes cleanly: skips npm install, login, kv create; reuses exact same secrets; completes Step 6 & 7!
    rc = setup_worker.main(["--timezone", "America/Chicago", "--secrets-file", str(secrets_file), "--non-interactive"])
    assert rc == 0
    assert events == [
        "deploy",
        "secret_put:API_TOKEN",
        "secret_put:TOKEN_ENCRYPTION_KEY",
        "bootstrap_garmin:2",
        "verify:https://garmin-elevation-worker.resume.workers.dev",
    ]
    saved_after_resume = setup_worker.LocalSecrets.model_validate_json(secrets_file.read_text(encoding="utf-8"))
    assert saved_after_resume == saved_after_failure
