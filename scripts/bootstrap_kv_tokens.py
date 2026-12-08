# /// script
# requires-python = ">=3.12"
# dependencies = [
#   "garminconnect>=0.3.22",
#   "curl-cffi>=0.17.0",
#   "cryptography>=44.0.0",
#   "pydantic>=2.10.0",
# ]
# ///
"""Bootstrap encrypted Garmin DI OAuth tokens into Cloudflare KV.

Authenticates interactively with Garmin Connect (or reuses ~/.garminconnect),
encrypts the token JSON with AES-256-GCM using TOKEN_ENCRYPTION_KEY, and writes
the ciphertext envelope to Cloudflare KV under `garmin_tokens:v1`.
"""

from __future__ import annotations

import argparse
import base64
import getpass
import json
import os
import secrets
import subprocess
import sys
import tempfile
from pathlib import Path

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from garminconnect import Garmin
from pydantic import BaseModel, Field

DEFAULT_TOKENSTORE = Path("~/.garminconnect").expanduser()
KV_KEY = "garmin_tokens:v1"
AES_KEY_BYTES = 32
AES_IV_BYTES = 12


class GarminTokenPayload(BaseModel):
    di_token: str = Field(min_length=1)
    di_refresh_token: str = Field(min_length=1)
    di_client_id: str = Field(min_length=1)


class EncryptedEnvelope(BaseModel):
    v: int = 1
    alg: str = "A256GCM"
    iv: str
    ct: str


def encrypt_tokens(tokens: GarminTokenPayload, base64_key: str) -> EncryptedEnvelope:
    key_bytes = base64.b64decode(base64_key.strip(), validate=True)
    if len(key_bytes) != AES_KEY_BYTES:
        raise SystemExit(
            f"TOKEN_ENCRYPTION_KEY must decode to {AES_KEY_BYTES} bytes, got {len(key_bytes)}."
        )
    iv = secrets.token_bytes(AES_IV_BYTES)
    plaintext = tokens.model_dump_json().encode("utf-8")
    ciphertext = AESGCM(key_bytes).encrypt(iv, plaintext, None)
    return EncryptedEnvelope(
        iv=base64.b64encode(iv).decode("ascii"),
        ct=base64.b64encode(ciphertext).decode("ascii"),
    )


def obtain_tokens(tokenstore: Path, force_login: bool) -> GarminTokenPayload:
    token_file = tokenstore / "garmin_tokens.json"
    if not force_login and token_file.exists():
        raw = json.loads(token_file.read_text(encoding="utf-8"))
        return GarminTokenPayload.model_validate(raw)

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
    return GarminTokenPayload.model_validate_json(client.client.dumps())


def upload_to_kv(
    worker_dir: Path,
    envelope: EncryptedEnvelope,
    wrangler_config: str | None = None,
) -> None:
    fd, tmp_path = tempfile.mkstemp(prefix="garmin_kv_", suffix=".json")
    try:
        os.chmod(tmp_path, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(envelope.model_dump_json())

        cmd = [
            "npx",
            "--yes",
            "wrangler",
            "kv",
            "key",
            "put",
            "--binding",
            "VERT_KV",
            "--remote",
            KV_KEY,
            "--path",
            tmp_path,
        ]
        if wrangler_config:
            cmd.extend(["--config", wrangler_config])

        subprocess.run(
            cmd,
            cwd=worker_dir,
            check=True,
        )
    finally:
        Path(tmp_path).unlink(missing_ok=True)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Encrypt Garmin DI OAuth tokens and seed Cloudflare KV."
    )
    parser.add_argument(
        "--fresh-login",
        action="store_true",
        help="Force a fresh Garmin login instead of reusing ~/.garminconnect",
    )
    parser.add_argument(
        "--tokenstore",
        default=str(DEFAULT_TOKENSTORE),
        help="Local Garmin token directory (default: ~/.garminconnect)",
    )
    parser.add_argument(
        "--worker-dir",
        default="worker",
        help="Path to the Cloudflare Worker directory containing wrangler.jsonc",
    )
    parser.add_argument(
        "--wrangler-config",
        default=None,
        help="Optional wrangler config filename inside worker-dir (e.g. wrangler.local.jsonc)",
    )
    return parser


def main() -> int:
    args = build_parser().parse_args()
    base64_key = os.getenv("TOKEN_ENCRYPTION_KEY") or getpass.getpass(
        "TOKEN_ENCRYPTION_KEY (base64 32-byte key, hidden): "
    )
    worker_dir = Path(args.worker_dir).resolve()
    wrangler_config = args.wrangler_config
    if wrangler_config is None and (worker_dir / "wrangler.local.jsonc").exists():
        wrangler_config = "wrangler.local.jsonc"
    tokens = obtain_tokens(Path(args.tokenstore).expanduser(), args.fresh_login)
    envelope = encrypt_tokens(tokens, base64_key)
    upload_to_kv(worker_dir, envelope, wrangler_config=wrangler_config)
    print(f"Uploaded encrypted Garmin tokens to Cloudflare KV key '{KV_KEY}'.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
