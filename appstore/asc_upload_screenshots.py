#!/usr/bin/env python3
"""
Idempotent App Store Connect 6.9" iPhone screenshot uploader for Passline.

Uploads PNGs from:
  - appstore/screenshots/en-US/*.png
  - appstore/screenshots/zh-Hans/*.png

Auth (environment variables, with defaults for local Key SYCLKBZ2DJ):
  - ASC_KEY_ID     (default: SYCLKBZ2DJ)
  - ASC_ISSUER_ID  (default: b246988e-cca6-40cc-bffd-99f1e285234c)
  - ASC_KEY_PATH   (default: ~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8)

Never prints private key contents or JWT tokens. Does NOT submit for review.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

APP_ID = "6853048541"
VERSION_ID = "c0c4c9b3-d15f-408c-9002-80987e2ed339"
DEFAULT_DISPLAY_TYPE = "APP_IPHONE_67"
LOCALES = ("en-US", "zh-Hans")

BASE_URL = "https://api.appstoreconnect.apple.com"
REPO_ROOT = Path(__file__).resolve().parent.parent
SHOTS_ROOT = REPO_ROOT / "appstore" / "screenshots"


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def der_to_raw_rs(der: bytes, size: int = 32) -> bytes:
    idx = 1
    if der[idx] & 0x80:
        idx += 1 + (der[idx] & 0x7F)
    else:
        idx += 1
    r_len = der[idx + 1]
    r = der[idx + 2 : idx + 2 + r_len]
    idx += 2 + r_len
    s_len = der[idx + 1]
    s = der[idx + 2 : idx + 2 + s_len]
    return r.lstrip(b"\x00").rjust(size, b"\x00") + s.lstrip(b"\x00").rjust(size, b"\x00")


def make_jwt(key_id: str, issuer_id: str, key_path: str) -> str:
    now = int(time.time())
    header = b64url(
        json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}, separators=(",", ":")).encode()
    )
    payload = b64url(
        json.dumps(
            {"iss": issuer_id, "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
            separators=(",", ":"),
        ).encode()
    )
    signing_input = f"{header}.{payload}".encode("ascii")
    der_sig = subprocess.check_output(
        ["openssl", "dgst", "-sha256", "-sign", key_path], input=signing_input
    )
    return f"{header}.{payload}.{b64url(der_to_raw_rs(der_sig))}"


class ASCClient:
    def __init__(self, key_id: str, issuer_id: str, key_path: str):
        self._token = make_jwt(key_id, issuer_id, key_path)

    def request(self, method: str, path: str, body: dict | None = None) -> tuple[int, dict | str]:
        url = path if path.startswith("https://") else f"{BASE_URL}{path}"
        headers = {
            "Authorization": f"Bearer {self._token}",
            "Accept": "application/json",
        }
        data = None
        if body is not None:
            data = json.dumps(body, ensure_ascii=False).encode("utf-8")
            headers["Content-Type"] = "application/json"
        req = urllib.request.Request(url, data=data, headers=headers, method=method)
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                raw = resp.read().decode("utf-8")
                return resp.status, json.loads(raw) if raw else {}
        except urllib.error.HTTPError as e:
            raw = e.read().decode("utf-8", errors="replace")
            try:
                return e.code, json.loads(raw)
            except Exception:
                return e.code, raw


def upload_chunk(op: dict, file_bytes: bytes) -> int:
    offset = int(op["offset"])
    length = int(op["length"])
    chunk = file_bytes[offset : offset + length]
    headers = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
    req = urllib.request.Request(
        op["url"], data=chunk, headers=headers, method=op.get("method", "PUT")
    )
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return resp.status
    except urllib.error.HTTPError as e:
        body = e.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"Chunk PUT failed HTTP {e.code}: {body[:300]}")


def log_err(prefix: str, st: int, resp: dict | str) -> None:
    print(f"[ERR] {prefix} -> HTTP {st}")
    if isinstance(resp, dict) and "errors" in resp:
        for e in resp["errors"]:
            print(f"      code={e.get('code')} title={e.get('title')} detail={e.get('detail')}")
    else:
        print(f"      {str(resp)[:400]}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Upload 6.9\" Passline screenshots to ASC")
    parser.add_argument("--display-type", default=DEFAULT_DISPLAY_TYPE)
    parser.add_argument("--poll-seconds", type=int, default=60)
    args = parser.parse_args()

    key_id = os.environ.get("ASC_KEY_ID", "SYCLKBZ2DJ")
    issuer_id = os.environ.get("ASC_ISSUER_ID", "b246988e-cca6-40cc-bffd-99f1e285234c")
    key_path = os.path.expanduser(
        os.environ.get("ASC_KEY_PATH", f"~/.appstoreconnect/private_keys/AuthKey_{key_id}.p8")
    )
    if not os.path.isfile(key_path):
        print(f"ERROR: API key not found at {key_path}", file=sys.stderr)
        return 1

    # Pre-check local files
    locale_files: dict[str, list[Path]] = {}
    for loc in LOCALES:
        d = SHOTS_ROOT / loc
        files = sorted(d.glob("*.png"))
        if not files:
            print(f"ERROR: No PNG files found in {d}", file=sys.stderr)
            return 1
        locale_files[loc] = files
        print(f"Local {loc}: {len(files)} PNGs -> {[f.name for f in files]}")

    client = ASCClient(key_id, issuer_id, key_path)

    # 1. Fetch version localizations
    st, locs_resp = client.request(
        "GET", f"/v1/appStoreVersions/{VERSION_ID}/appStoreVersionLocalizations"
    )
    if st != 200 or not isinstance(locs_resp, dict):
        log_err("GET appStoreVersionLocalizations", st, locs_resp)
        return 1
    loc_ids = {item["attributes"]["locale"]: item["id"] for item in locs_resp.get("data", [])}
    print(f"[OK] Version localizations: {loc_ids}")

    set_ids: dict[str, tuple[str, str]] = {}

    # 2. For each locale, get/create screenshot set, clear existing, upload & commit
    for loc in LOCALES:
        loc_id = loc_ids.get(loc)
        if not loc_id:
            print(f"[ERR] Missing localization {loc} on version {VERSION_ID}")
            return 1

        st, sets_resp = client.request(
            "GET", f"/v1/appStoreVersionLocalizations/{loc_id}/appScreenshotSets"
        )
        if st != 200 or not isinstance(sets_resp, dict):
            log_err(f"GET appScreenshotSets ({loc})", st, sets_resp)
            return 1

        display_type = args.display_type
        set_id = None
        for s in sets_resp.get("data", []):
            if s["attributes"].get("screenshotDisplayType") == display_type:
                set_id = s["id"]
                break

        if not set_id:
            st, create_resp = client.request(
                "POST",
                "/v1/appScreenshotSets",
                {
                    "data": {
                        "type": "appScreenshotSets",
                        "attributes": {"screenshotDisplayType": display_type},
                        "relationships": {
                            "appStoreVersionLocalization": {
                                "data": {"type": "appStoreVersionLocalizations", "id": loc_id}
                            }
                        },
                    }
                },
            )
            if st not in (200, 201) or not isinstance(create_resp, dict):
                log_err(f"POST appScreenshotSets ({loc}, {display_type})", st, create_resp)
                return 1
            set_id = create_resp["data"]["id"]
            print(f"[OK] Created appScreenshotSet ({loc}, {display_type}) -> id={set_id}")
        else:
            print(f"[OK] Found existing appScreenshotSet ({loc}, {display_type}) -> id={set_id}")

        set_ids[loc] = (set_id, display_type)

        # Clear any existing screenshots in this set so re-runs stay clean and ordered
        st, existing_shots = client.request("GET", f"/v1/appScreenshotSets/{set_id}/appScreenshots")
        if st == 200 and isinstance(existing_shots, dict):
            old_items = existing_shots.get("data", [])
            for old in old_items:
                st_del, resp_del = client.request("DELETE", f"/v1/appScreenshots/{old['id']}")
                if st_del not in (200, 204):
                    log_err(f"DELETE stale screenshot {old['id']}", st_del, resp_del)
                    return 1
            if old_items:
                print(f"[OK] Cleared {len(old_items)} stale screenshot(s) in {loc}")

        uploaded_ids: list[str] = []
        for png_path in locale_files[loc]:
            raw = png_path.read_bytes()
            md5_hex = hashlib.md5(raw).hexdigest()
            size = len(raw)

            # Reserve
            st, res = client.request(
                "POST",
                "/v1/appScreenshots",
                {
                    "data": {
                        "type": "appScreenshots",
                        "attributes": {
                            "fileName": png_path.name,
                            "fileSize": size,
                        },
                        "relationships": {
                            "appScreenshotSet": {
                                "data": {"type": "appScreenshotSets", "id": set_id}
                            }
                        },
                    }
                },
            )
            if st not in (200, 201) or not isinstance(res, dict):
                log_err(f"POST appScreenshots reserve ({loc}/{png_path.name})", st, res)
                return 1

            shot_id = res["data"]["id"]
            ops = res["data"]["attributes"].get("uploadOperations", [])
            if not ops:
                print(f"[ERR] No uploadOperations returned for {loc}/{png_path.name}")
                return 1

            # Upload chunks
            for op in ops:
                put_st = upload_chunk(op, raw)
                if not (200 <= put_st < 300):
                    print(f"[ERR] Chunk upload HTTP {put_st} for {loc}/{png_path.name}")
                    return 1

            # Commit
            st, commit = client.request(
                "PATCH",
                f"/v1/appScreenshots/{shot_id}",
                {
                    "data": {
                        "type": "appScreenshots",
                        "id": shot_id,
                        "attributes": {
                            "uploaded": True,
                            "sourceFileChecksum": md5_hex,
                        },
                    }
                },
            )
            if st not in (200, 201):
                log_err(f"PATCH appScreenshots commit ({loc}/{png_path.name})", st, commit)
                return 1

            uploaded_ids.append(shot_id)
            print(f"[OK] Uploaded & committed {loc}/{png_path.name} ({size}B, {len(ops)} op) -> id={shot_id}")

        # Enforce explicit 01..05 order
        st, ord_resp = client.request(
            "PATCH",
            f"/v1/appScreenshotSets/{set_id}/relationships/appScreenshots",
            {"data": [{"type": "appScreenshots", "id": sid} for sid in uploaded_ids]},
        )
        if st not in (200, 204):
            log_err(f"PATCH screenshot order ({loc})", st, ord_resp)
            return 1
        print(f"[OK] Enforced 01..05 order for {loc}")

    # 3. Poll delivery states until all COMPLETE or poll timeout
    deadline = time.time() + args.poll_seconds
    final_states: dict[str, list[dict]] = {}
    while True:
        all_complete = True
        any_failed = False
        final_states = {}
        for loc, (set_id, _) in set_ids.items():
            st, resp = client.request("GET", f"/v1/appScreenshotSets/{set_id}/appScreenshots")
            if st != 200 or not isinstance(resp, dict):
                log_err(f"GET screenshots poll ({loc})", st, resp)
                return 1
            items = []
            for s in resp.get("data", []):
                a = s["attributes"]
                ads = a.get("assetDeliveryState") or {}
                state = ads.get("state")
                errs = ads.get("errors") or []
                items.append(
                    {
                        "id": s["id"],
                        "fileName": a.get("fileName"),
                        "state": state,
                        "errors": errs,
                    }
                )
                if state == "FAILED":
                    any_failed = True
                if state != "COMPLETE":
                    all_complete = False
            final_states[loc] = items

        if all_complete or any_failed or time.time() >= deadline:
            break
        time.sleep(5)

    print("\n=== SCREENSHOT DELIVERY SUMMARY ===")
    for loc, items in final_states.items():
        set_id, dtype = set_ids[loc]
        print(f"Locale {loc} (set={set_id}, displayType={dtype}, count={len(items)}):")
        for idx, it in enumerate(items, 1):
            err_str = f" errors={it['errors']}" if it["errors"] else ""
            print(f"  {idx}. {it['fileName']} -> {it['state']} (id={it['id']}){err_str}")

    # 4. Read-only ASC Version Readiness Summary
    print("\n=== ASC VERSION READINESS SUMMARY ===")
    st, ver = client.request(
        "GET",
        f"/v1/appStoreVersions/{VERSION_ID}?include=build,appStoreReviewDetail,appStoreVersionLocalizations",
    )
    if st == 200 and isinstance(ver, dict):
        va = ver["data"]["attributes"]
        print(
            f"Version: id={VERSION_ID} versionString={va.get('versionString')} "
            f"state={va.get('appStoreState')} copyright={va.get('copyright')!r} releaseType={va.get('releaseType')}"
        )
        for inc in ver.get("included", []):
            t = inc["type"]
            ia = inc["attributes"]
            if t == "builds":
                print(
                    f"  Build: id={inc['id']} version={ia.get('version')} "
                    f"processingState={ia.get('processingState')} "
                    f"usesNonExemptEncryption={ia.get('usesNonExemptEncryption')}"
                )
            elif t == "appStoreReviewDetails":
                print(
                    f"  ReviewDetail: {ia.get('contactFirstName')} {ia.get('contactLastName')} "
                    f"<{ia.get('contactEmail')}> {ia.get('contactPhone')} "
                    f"demoAccountRequired={ia.get('demoAccountRequired')} notes={len(ia.get('notes') or '')}ch"
                )
            elif t == "appStoreVersionLocalizations":
                loc = ia.get("locale")
                cnt = len(final_states.get(loc, []))
                print(
                    f"  Localization[{loc}]: screenshots={cnt} "
                    f"desc={len(ia.get('description') or '')}ch keywords={len(ia.get('keywords') or '')}ch "
                    f"support={ia.get('supportUrl')}"
                )

    failed = any(
        it["state"] == "FAILED" for items in final_states.values() for it in items
    )
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
