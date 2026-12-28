#!/usr/bin/env python3
"""
Idempotent App Store Connect draft metadata sync script for Passline.

Reads localized copy and App Review notes from:
  - appstore/metadata/en-US.md
  - appstore/metadata/zh-Hans.md
  - appstore/metadata/app-review-and-privacy.md

Auth (environment variables, with safe defaults for local Key SYCLKBZ2DJ):
  - ASC_KEY_ID     (default: SYCLKBZ2DJ)
  - ASC_ISSUER_ID  (default: b246988e-cca6-40cc-bffd-99f1e285234c)
  - ASC_KEY_PATH   (default: ~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8)

Never prints private key contents or JWT tokens. Does NOT submit for review.
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

APP_ID = "6853048541"
APP_INFO_ID = "7ea330a1-0b2d-44c0-abec-b8c9d198c417"
VERSION_ID = "c0c4c9b3-d15f-408c-9002-80987e2ed339"

BASE_URL = "https://api.appstoreconnect.apple.com"
REPO_ROOT = Path(__file__).resolve().parent.parent
METADATA_DIR = REPO_ROOT / "appstore" / "metadata"

PRIVACY_URL = "https://mercccccc.github.io/Passline/privacy.html"
SUPPORT_URL = "https://mercccccc.github.io/Passline/support.html"
MARKETING_URL = "https://mercccccc.github.io/Passline/"


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def der_to_raw_rs(der: bytes, size: int = 32) -> bytes:
    idx = 0
    if der[idx] != 0x30:
        raise ValueError("Unexpected DER signature prefix")
    idx += 1
    length = der[idx]
    idx += 1
    if length & 0x80:
        idx += length & 0x7F
    if der[idx] != 0x02:
        raise ValueError("Missing DER INTEGER r")
    r_len = der[idx + 1]
    r = der[idx + 2 : idx + 2 + r_len]
    idx += 2 + r_len
    if der[idx] != 0x02:
        raise ValueError("Missing DER INTEGER s")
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


def extract_fenced_after_heading(md_text: str, heading_pattern: str) -> str:
    pattern = rf"^#+\s+{heading_pattern}.*?```(?:text)?\n(.*?)\n```"
    m = re.search(pattern, md_text, flags=re.MULTILINE | re.DOTALL)
    if not m:
        raise RuntimeError(f"Could not find fenced block for heading matching: {heading_pattern}")
    return m.group(1).strip()


def extract_backtick_field(md_text: str, label_pattern: str) -> str:
    pattern = rf"\*\*{label_pattern}\*\*[^\n]*\n?\s*`([^`]+)`"
    m = re.search(pattern, md_text, flags=re.MULTILINE)
    if not m:
        raise RuntimeError(f"Could not find backtick field matching: {label_pattern}")
    return m.group(1).strip()


def extract_fallback_name(md_text: str) -> str | None:
    m = re.search(r"fallback[^`]*`([^`]+)`", md_text, flags=re.IGNORECASE)
    return m.group(1).strip() if m else None


def load_metadata() -> dict:
    en_md = (METADATA_DIR / "en-US.md").read_text(encoding="utf-8")
    zh_md = (METADATA_DIR / "zh-Hans.md").read_text(encoding="utf-8")
    review_md = (METADATA_DIR / "app-review-and-privacy.md").read_text(encoding="utf-8")

    return {
        "en-US": {
            "name": extract_backtick_field(en_md, r"App Name"),
            "fallbackName": extract_fallback_name(en_md) or "Passline - Travel Pass Wallet",
            "subtitle": extract_backtick_field(en_md, r"Subtitle"),
            "promotionalText": extract_fenced_after_heading(en_md, r"Promotional Text"),
            "keywords": extract_fenced_after_heading(en_md, r"Keywords"),
            "description": extract_fenced_after_heading(en_md, r"Description"),
            "privacyPolicyUrl": PRIVACY_URL,
            "supportUrl": SUPPORT_URL,
            "marketingUrl": MARKETING_URL,
        },
        "zh-Hans": {
            "name": extract_backtick_field(zh_md, r"App 名称"),
            "fallbackName": extract_fallback_name(zh_md) or "Passline - 离线旅行票据夹",
            "subtitle": extract_backtick_field(zh_md, r"副标题"),
            "promotionalText": extract_fenced_after_heading(zh_md, r"宣传文本"),
            "keywords": extract_fenced_after_heading(zh_md, r"关键词"),
            "description": extract_fenced_after_heading(zh_md, r"描述"),
            "privacyPolicyUrl": PRIVACY_URL,
            "supportUrl": SUPPORT_URL,
            "marketingUrl": MARKETING_URL,
        },
        "reviewNotes": extract_fenced_after_heading(review_md, r"App Review Notes"),
    }


def log_result(step: str, status: int, resp: dict | str) -> bool:
    ok = 200 <= status < 300
    marker = "OK" if ok else "ERR"
    print(f"[{marker}] {step} -> HTTP {status}")
    if not ok:
        if isinstance(resp, dict) and "errors" in resp:
            for err in resp["errors"]:
                print(
                    f"      code={err.get('code')} title={err.get('title')} "
                    f"detail={err.get('detail')} source={err.get('source')}"
                )
        else:
            print(f"      {str(resp)[:500]}")
    return ok


def main() -> int:
    parser = argparse.ArgumentParser(description="Sync Passline draft metadata to App Store Connect")
    parser.add_argument("--dry-run", action="store_true", help="Parse metadata and print summary without calling ASC")
    args = parser.parse_args()

    meta = load_metadata()
    for loc in ("zh-Hans", "en-US"):
        m = meta[loc]
        print(
            f"Parsed {loc}: name={m['name']!r} ({len(m['name'])}), "
            f"subtitle={m['subtitle']!r} ({len(m['subtitle'])}), "
            f"keywords={len(m['keywords'])} chars, promo={len(m['promotionalText'])} chars, "
            f"desc={len(m['description'])} chars"
        )
    print(f"Parsed reviewNotes: {len(meta['reviewNotes'])} chars")

    if args.dry_run:
        return 0

    key_id = os.environ.get("ASC_KEY_ID", "SYCLKBZ2DJ")
    issuer_id = os.environ.get("ASC_ISSUER_ID", "b246988e-cca6-40cc-bffd-99f1e285234c")
    key_path = os.path.expanduser(
        os.environ.get("ASC_KEY_PATH", f"~/.appstoreconnect/private_keys/AuthKey_{key_id}.p8")
    )
    if not os.path.isfile(key_path):
        print(f"ERROR: API key file not found: {key_path}", file=sys.stderr)
        return 1

    client = ASCClient(key_id, issuer_id, key_path)
    all_ok = True

    # 1. App-level attributes: contentRightsDeclaration
    st, resp = client.request(
        "PATCH",
        f"/v1/apps/{APP_ID}",
        {
            "data": {
                "type": "apps",
                "id": APP_ID,
                "attributes": {
                    "contentRightsDeclaration": "DOES_NOT_USE_THIRD_PARTY_CONTENT",
                },
            }
        },
    )
    all_ok &= log_result("1. PATCH /v1/apps (contentRightsDeclaration)", st, resp)

    # 2a. App Info categories (TRAVEL + UTILITIES)
    st, resp = client.request(
        "PATCH",
        f"/v1/appInfos/{APP_INFO_ID}",
        {
            "data": {
                "type": "appInfos",
                "id": APP_INFO_ID,
                "relationships": {
                    "primaryCategory": {"data": {"type": "appCategories", "id": "TRAVEL"}},
                    "secondaryCategory": {"data": {"type": "appCategories", "id": "UTILITIES"}},
                },
            }
        },
    )
    all_ok &= log_result("2a. PATCH /v1/appInfos (TRAVEL / UTILITIES)", st, resp)

    # 2b. App Info Localizations (zh-Hans + en-US)
    st, existing_info_locs = client.request("GET", f"/v1/appInfos/{APP_INFO_ID}/appInfoLocalizations")
    all_ok &= log_result("2b-get. GET appInfoLocalizations", st, existing_info_locs)
    info_loc_by_locale = {}
    if isinstance(existing_info_locs, dict):
        for item in existing_info_locs.get("data", []):
            info_loc_by_locale[item["attributes"]["locale"]] = item["id"]

    for loc in ("zh-Hans", "en-US"):
        m = meta[loc]
        attrs = {
            "name": m["name"],
            "subtitle": m["subtitle"],
            "privacyPolicyUrl": m["privacyPolicyUrl"],
        }
        if loc in info_loc_by_locale:
            loc_id = info_loc_by_locale[loc]
            st, resp = client.request(
                "PATCH",
                f"/v1/appInfoLocalizations/{loc_id}",
                {"data": {"type": "appInfoLocalizations", "id": loc_id, "attributes": attrs}},
            )
            if st == 409 and "DUPLICATE" in json.dumps(resp):
                attrs["name"] = m["fallbackName"]
                print(f"      -> Name {m['name']!r} taken in {loc}; retrying with fallback {attrs['name']!r}")
                st, resp = client.request(
                    "PATCH",
                    f"/v1/appInfoLocalizations/{loc_id}",
                    {"data": {"type": "appInfoLocalizations", "id": loc_id, "attributes": attrs}},
                )
            all_ok &= log_result(f"2b. PATCH appInfoLocalization ({loc}, name={attrs['name']!r})", st, resp)
        else:
            attrs["locale"] = loc
            st, resp = client.request(
                "POST",
                "/v1/appInfoLocalizations",
                {
                    "data": {
                        "type": "appInfoLocalizations",
                        "attributes": attrs,
                        "relationships": {
                            "appInfo": {"data": {"type": "appInfos", "id": APP_INFO_ID}}
                        },
                    }
                },
            )
            if st == 409 and "DUPLICATE" in json.dumps(resp):
                attrs["name"] = m["fallbackName"]
                print(f"      -> Name {m['name']!r} taken in {loc}; retrying with fallback {attrs['name']!r}")
                st, resp = client.request(
                    "POST",
                    "/v1/appInfoLocalizations",
                    {
                        "data": {
                            "type": "appInfoLocalizations",
                            "attributes": attrs,
                            "relationships": {
                                "appInfo": {"data": {"type": "appInfos", "id": APP_INFO_ID}}
                            },
                        }
                    },
                )
            all_ok &= log_result(f"2b. POST appInfoLocalization ({loc}, name={attrs['name']!r})", st, resp)

    # 2c. Age Rating Declaration (4+)
    st, age_get = client.request("GET", f"/v1/appInfos/{APP_INFO_ID}/ageRatingDeclaration")
    all_ok &= log_result("2c-get. GET ageRatingDeclaration", st, age_get)
    age_id = age_get["data"]["id"] if isinstance(age_get, dict) and "data" in age_get else APP_INFO_ID
    age_attrs = {
        "advertising": False,
        "ageAssurance": False,
        "alcoholTobaccoOrDrugUseOrReferences": "NONE",
        "contests": "NONE",
        "datingAndRelationships": False,
        "gambling": False,
        "gamblingSimulated": "NONE",
        "gunsOrOtherWeapons": "NONE",
        "healthOrWellnessTopics": False,
        "horrorOrFearThemes": "NONE",
        "lootBox": False,
        "matureOrSuggestiveThemes": "NONE",
        "medicalOrTreatmentInformation": "NONE",
        "messagingAndChat": False,
        "parentalControls": False,
        "profanityOrCrudeHumor": "NONE",
        "sexualContentGraphicAndNudity": "NONE",
        "sexualContentOrNudity": "NONE",
        "sharedLocation": False,
        "socialMedia": False,
        "socialMediaAgeRestricted": False,
        "unrestrictedWebAccess": False,
        "userGeneratedContent": False,
        "violenceCartoonOrFantasy": "NONE",
        "violenceRealistic": "NONE",
        "violenceRealisticProlongedGraphicOrSadistic": "NONE",
        "ageRatingOverrideV2": "NONE",
        "koreaAgeRatingOverride": "NONE",
    }
    st, resp = client.request(
        "PATCH",
        f"/v1/ageRatingDeclarations/{age_id}",
        {"data": {"type": "ageRatingDeclarations", "id": age_id, "attributes": age_attrs}},
    )
    all_ok &= log_result("2c. PATCH ageRatingDeclaration (4+)", st, resp)

    # 3a. App Store Version (1.0.0, copyright, releaseType)
    st, resp = client.request(
        "PATCH",
        f"/v1/appStoreVersions/{VERSION_ID}",
        {
            "data": {
                "type": "appStoreVersions",
                "id": VERSION_ID,
                "attributes": {
                    "versionString": "1.0.0",
                    "copyright": "© 2026 Hongliang Wang",
                    "releaseType": "AFTER_APPROVAL",
                },
            }
        },
    )
    all_ok &= log_result("3a. PATCH /v1/appStoreVersions (1.0.0, copyright)", st, resp)

    # 3b. App Store Version Localizations (zh-Hans + en-US)
    st, existing_ver_locs = client.request(
        "GET", f"/v1/appStoreVersions/{VERSION_ID}/appStoreVersionLocalizations"
    )
    all_ok &= log_result("3b-get. GET appStoreVersionLocalizations", st, existing_ver_locs)
    ver_loc_by_locale = {}
    if isinstance(existing_ver_locs, dict):
        for item in existing_ver_locs.get("data", []):
            ver_loc_by_locale[item["attributes"]["locale"]] = item["id"]

    for loc in ("zh-Hans", "en-US"):
        m = meta[loc]
        attrs = {
            "description": m["description"],
            "keywords": m["keywords"],
            "promotionalText": m["promotionalText"],
            "supportUrl": m["supportUrl"],
            "marketingUrl": m["marketingUrl"],
        }
        if loc in ver_loc_by_locale:
            loc_id = ver_loc_by_locale[loc]
            st, resp = client.request(
                "PATCH",
                f"/v1/appStoreVersionLocalizations/{loc_id}",
                {
                    "data": {
                        "type": "appStoreVersionLocalizations",
                        "id": loc_id,
                        "attributes": attrs,
                    }
                },
            )
            all_ok &= log_result(f"3b. PATCH appStoreVersionLocalization ({loc})", st, resp)
        else:
            attrs["locale"] = loc
            st, resp = client.request(
                "POST",
                "/v1/appStoreVersionLocalizations",
                {
                    "data": {
                        "type": "appStoreVersionLocalizations",
                        "attributes": attrs,
                        "relationships": {
                            "appStoreVersion": {
                                "data": {"type": "appStoreVersions", "id": VERSION_ID}
                            }
                        },
                    }
                },
            )
            all_ok &= log_result(f"3b. POST appStoreVersionLocalization ({loc})", st, resp)

    # 4. App Review Details
    st, rev_get = client.request("GET", f"/v1/appStoreVersions/{VERSION_ID}/appStoreReviewDetail")
    all_ok &= log_result("4-get. GET appStoreReviewDetail", st, rev_get)
    rev_attrs = {
        "contactFirstName": "Hongliang",
        "contactLastName": "Wang",
        "contactEmail": "mercccccc02@gmail.com",
        "contactPhone": "+8613263068602",
        "demoAccountRequired": False,
        "notes": meta["reviewNotes"],
    }
    existing_rev = rev_get.get("data") if isinstance(rev_get, dict) else None
    if existing_rev and existing_rev.get("id"):
        rev_id = existing_rev["id"]
        st, resp = client.request(
            "PATCH",
            f"/v1/appStoreReviewDetails/{rev_id}",
            {"data": {"type": "appStoreReviewDetails", "id": rev_id, "attributes": rev_attrs}},
        )
        all_ok &= log_result("4. PATCH appStoreReviewDetails", st, resp)
    else:
        st, resp = client.request(
            "POST",
            "/v1/appStoreReviewDetails",
            {
                "data": {
                    "type": "appStoreReviewDetails",
                    "attributes": rev_attrs,
                    "relationships": {
                        "appStoreVersion": {
                            "data": {"type": "appStoreVersions", "id": VERSION_ID}
                        }
                    },
                }
            },
        )
        all_ok &= log_result("4. POST appStoreReviewDetails", st, resp)

    # 5a. Pricing: Free (baseTerritory = USA)
    st, pp_resp = client.request(
        "GET", f"/v1/apps/{APP_ID}/appPricePoints?filter[territory]=USA&limit=10"
    )
    all_ok &= log_result("5a-get. GET USA appPricePoints", st, pp_resp)
    free_pp_id = None
    if isinstance(pp_resp, dict):
        for pp in pp_resp.get("data", []):
            if str(pp.get("attributes", {}).get("customerPrice")) in ("0", "0.0", "0.00"):
                free_pp_id = pp["id"]
                break
    if not free_pp_id:
        print("[ERR] Could not locate Free (0.0) USA price point")
        all_ok = False
    else:
        st, resp = client.request(
            "POST",
            "/v1/appPriceSchedules",
            {
                "data": {
                    "type": "appPriceSchedules",
                    "relationships": {
                        "app": {"data": {"type": "apps", "id": APP_ID}},
                        "baseTerritory": {"data": {"type": "territories", "id": "USA"}},
                        "manualPrices": {
                            "data": [{"type": "appPrices", "id": "${price1}"}]
                        },
                    },
                },
                "included": [
                    {
                        "type": "appPrices",
                        "id": "${price1}",
                        "attributes": {"startDate": None},
                        "relationships": {
                            "appPricePoint": {
                                "data": {"type": "appPricePoints", "id": free_pp_id}
                            }
                        },
                    }
                ],
            },
        )
        all_ok &= log_result(f"5a. POST /v1/appPriceSchedules (Free USA={free_pp_id})", st, resp)

    # 5b. Availability v2: Worldwide EXCEPT China Mainland (CHN), availableInNewTerritories = true
    st_av, existing_av = client.request("GET", f"/v1/apps/{APP_ID}/appAvailabilityV2")
    if st_av == 200 and isinstance(existing_av, dict) and existing_av.get("data"):
        av_id = existing_av["data"]["id"]
        st_ta, ta_resp = client.request(
            "GET", f"/v2/appAvailabilities/{av_id}/territoryAvailabilities?include=territory&limit=200"
        )
        all_ok &= log_result("5b-get. GET existing territoryAvailabilities", st_ta, ta_resp)
        if st_ta == 200 and isinstance(ta_resp, dict):
            mismatched = []
            for ta in ta_resp.get("data", []):
                tid = ta.get("relationships", {}).get("territory", {}).get("data", {}).get("id")
                want = tid != "CHN"
                if ta.get("attributes", {}).get("available") != want:
                    mismatched.append((ta["id"], tid, want))
            if not mismatched:
                print("[OK] 5b. AvailabilityV2 already matches Worldwide excl. CHN (idempotent)")
            else:
                for ta_id, tid, want in mismatched:
                    attrs = {"available": want}
                    if want:
                        attrs["releaseDate"] = None
                        attrs["preOrderEnabled"] = False
                    st_p, resp_p = client.request(
                        "PATCH",
                        f"/v1/territoryAvailabilities/{ta_id}",
                        {"data": {"type": "territoryAvailabilities", "id": ta_id, "attributes": attrs}},
                    )
                    all_ok &= log_result(f"5b. PATCH territoryAvailability ({tid}={want})", st_p, resp_p)
    else:
        territories = []
        next_url = "/v1/territories?limit=200"
        while next_url:
            st, t_resp = client.request("GET", next_url)
            if not log_result("5b-get. GET /v1/territories", st, t_resp):
                all_ok = False
                break
            territories.extend([t["id"] for t in t_resp.get("data", [])])
            next_url = t_resp.get("links", {}).get("next")

        if territories:
            ta_refs = []
            included = []
            for idx, tid in enumerate(territories):
                local_id = f"${{ta_{idx}}}"
                ta_refs.append({"type": "territoryAvailabilities", "id": local_id})
                attrs = {"available": (tid != "CHN")}
                if tid != "CHN":
                    attrs["releaseDate"] = None
                    attrs["preOrderEnabled"] = False
                included.append(
                    {
                        "type": "territoryAvailabilities",
                        "id": local_id,
                        "attributes": attrs,
                        "relationships": {
                            "territory": {"data": {"type": "territories", "id": tid}}
                        },
                    }
                )
            st, resp = client.request(
                "POST",
                "/v2/appAvailabilities",
                {
                    "data": {
                        "type": "appAvailabilities",
                        "attributes": {"availableInNewTerritories": True},
                        "relationships": {
                            "app": {"data": {"type": "apps", "id": APP_ID}},
                            "territoryAvailabilities": {"data": ta_refs},
                        },
                    },
                    "included": included,
                },
            )
            all_ok &= log_result(
                f"5b. POST /v2/appAvailabilities ({len(territories) - 1}/{len(territories)} territories, excl. CHN)",
                st,
                resp,
            )

    # 6. Verification Read-Back
    print("\n=== VERIFICATION READ-BACK ===")
    st, app_chk = client.request("GET", f"/v1/apps/{APP_ID}")
    if st == 200:
        a = app_chk["data"]["attributes"]
        print(f"App: name={a.get('name')} bundleId={a.get('bundleId')} contentRights={a.get('contentRightsDeclaration')}")

    st, info_chk = client.request(
        "GET",
        f"/v1/appInfos/{APP_INFO_ID}?include=primaryCategory,secondaryCategory,appInfoLocalizations",
    )
    if st == 200:
        d = info_chk["data"]
        rel = d.get("relationships", {})
        print(
            f"AppInfo: state={d['attributes'].get('appStoreState')} "
            f"ageRating={d['attributes'].get('appStoreAgeRating')} "
            f"primary={rel.get('primaryCategory', {}).get('data', {}).get('id')} "
            f"secondary={rel.get('secondaryCategory', {}).get('data', {}).get('id')}"
        )
        for inc in info_chk.get("included", []):
            if inc["type"] == "appInfoLocalizations":
                ia = inc["attributes"]
                print(
                    f"  InfoLoc[{ia.get('locale')}]: name={ia.get('name')!r} "
                    f"subtitle={ia.get('subtitle')!r} privacy={ia.get('privacyPolicyUrl')}"
                )

    st, ver_chk = client.request(
        "GET",
        f"/v1/appStoreVersions/{VERSION_ID}?include=appStoreVersionLocalizations,appStoreReviewDetail",
    )
    if st == 200:
        va = ver_chk["data"]["attributes"]
        print(
            f"Version: versionString={va.get('versionString')} state={va.get('appStoreState')} "
            f"copyright={va.get('copyright')!r} releaseType={va.get('releaseType')}"
        )
        for inc in ver_chk.get("included", []):
            if inc["type"] == "appStoreVersionLocalizations":
                la = inc["attributes"]
                print(
                    f"  VerLoc[{la.get('locale')}]: keywords={len(la.get('keywords') or '')}ch "
                    f"promo={len(la.get('promotionalText') or '')}ch "
                    f"desc={len(la.get('description') or '')}ch "
                    f"support={la.get('supportUrl')} marketing={la.get('marketingUrl')}"
                )
            elif inc["type"] == "appStoreReviewDetails":
                ra = inc["attributes"]
                print(
                    f"  ReviewDetail: {ra.get('contactFirstName')} {ra.get('contactLastName')} "
                    f"<{ra.get('contactEmail')}> {ra.get('contactPhone')} "
                    f"demoAccountRequired={ra.get('demoAccountRequired')} notes={len(ra.get('notes') or '')}ch"
                )

    st, sched_chk = client.request(
        "GET", f"/v1/apps/{APP_ID}/appPriceSchedule?include=baseTerritory,manualPrices"
    )
    if st == 200:
        rel = sched_chk["data"].get("relationships", {})
        base_t = rel.get("baseTerritory", {}).get("data", {}).get("id")
        mp_count = len(rel.get("manualPrices", {}).get("data", []))
        print(f"PriceSchedule: baseTerritory={base_t} manualPrices={mp_count}")

    st, avail_chk = client.request("GET", f"/v1/apps/{APP_ID}/appAvailabilityV2")
    if st == 200 and isinstance(avail_chk, dict):
        av_id = avail_chk["data"]["id"]
        av = avail_chk["data"]["attributes"]
        st2, ta_chk = client.request(
            "GET", f"/v2/appAvailabilities/{av_id}/territoryAvailabilities?include=territory&limit=200"
        )
        if st2 == 200 and isinstance(ta_chk, dict):
            ta_list = ta_chk.get("data", [])
            enabled = [i for i in ta_list if i["attributes"].get("available") is True]
            disabled_ids = [
                i.get("relationships", {}).get("territory", {}).get("data", {}).get("id")
                for i in ta_list
                if i["attributes"].get("available") is False
            ]
            print(
                f"AvailabilityV2: id={av_id} availableInNewTerritories={av.get('availableInNewTerritories')} "
                f"enabled={len(enabled)} disabled={len(disabled_ids)} ({disabled_ids})"
            )

    return 0 if all_ok else 2


if __name__ == "__main__":
    sys.exit(main())
