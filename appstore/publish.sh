#!/usr/bin/env bash
set -euo pipefail

# Passline App Store Connect Build, Validate & Upload Script
#
# Required environment variables:
#   ASC_KEY_ID     - App Store Connect API Key ID (e.g. AB12CD34EF)
#   ASC_ISSUER_ID  - App Store Connect API Issuer UUID
#
# Optional environment variables:
#   ASC_KEY_PATH   - Path to AuthKey_<KEY_ID>.p8
#                    (default: ~/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8)
#   BUILD_DIR      - Output directory for .xcarchive and exported .ipa
#                    (default: <repo>/build/appstore)
#
# Usage:
#   ./appstore/publish.sh --validate-only
#   ./appstore/publish.sh --upload
#   ./appstore/publish.sh --upload --altool
#   ./appstore/publish.sh --upload --skip-archive

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

PROJECT_PATH="${REPO_ROOT}/Passline.xcodeproj"
SCHEME="Passline"
CONFIGURATION="Release"
BUILD_DIR="${BUILD_DIR:-${REPO_ROOT}/build/appstore}"
ARCHIVE_PATH="${BUILD_DIR}/Passline.xcarchive"
EXPORT_DIR="${BUILD_DIR}/export"

MODE=""
USE_ALTOOL=0
SKIP_ARCHIVE=0
DO_CLEAN=0

usage() {
  cat <<'EOF'
Usage: ./appstore/publish.sh (--validate-only | --upload) [options]

Modes (choose one):
  --validate-only   Archive, export signed IPA locally, and validate with xcrun altool
  --upload          Archive and upload build directly to App Store Connect

Options:
  --altool          With --upload, export IPA locally and upload via xcrun altool
  --skip-archive    Reuse existing Passline.xcarchive in BUILD_DIR
  --clean           Run xcodebuild clean before archiving
  -h, --help        Show this help message

Required environment variables:
  ASC_KEY_ID        App Store Connect API Key ID
  ASC_ISSUER_ID     App Store Connect API Issuer ID
  ASC_KEY_PATH      Optional path to .p8 file (default: ~/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --validate-only)
      MODE="validate"
      shift
      ;;
    --upload)
      MODE="upload"
      shift
      ;;
    --altool)
      USE_ALTOOL=1
      shift
      ;;
    --skip-archive)
      SKIP_ARCHIVE=1
      shift
      ;;
    --clean)
      DO_CLEAN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: Unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ -z "${MODE}" ]]; then
  echo "Error: Specify either --validate-only or --upload." >&2
  usage >&2
  exit 1
fi

if [[ -z "${ASC_KEY_ID:-}" ]]; then
  echo "Error: ASC_KEY_ID environment variable is required." >&2
  exit 1
fi

if [[ -z "${ASC_ISSUER_ID:-}" ]]; then
  echo "Error: ASC_ISSUER_ID environment variable is required." >&2
  exit 1
fi

ASC_KEY_PATH="${ASC_KEY_PATH:-${HOME}/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
if [[ ! -f "${ASC_KEY_PATH}" ]]; then
  echo "Error: App Store Connect API key file not found at: ${ASC_KEY_PATH}" >&2
  echo "Place your AuthKey_${ASC_KEY_ID}.p8 file there or set ASC_KEY_PATH." >&2
  exit 1
fi

if [[ ! -d "${PROJECT_PATH}" ]]; then
  echo "Error: Xcode project not found at: ${PROJECT_PATH}" >&2
  exit 1
fi

mkdir -p "${BUILD_DIR}"

echo "==> Passline Release Pipeline (${MODE})"
echo "    Project:   ${PROJECT_PATH}"
echo "    Scheme:    ${SCHEME} (${CONFIGURATION})"
echo "    Key ID:    ${ASC_KEY_ID}"
echo "    Key File:  present (path verified, contents never printed)"
echo "    Output:    ${BUILD_DIR}"

AUTH_ARGS=(
  -authenticationKeyPath "${ASC_KEY_PATH}"
  -authenticationKeyID "${ASC_KEY_ID}"
  -authenticationKeyIssuerID "${ASC_ISSUER_ID}"
  -allowProvisioningUpdates
)

if [[ "${SKIP_ARCHIVE}" -eq 0 ]]; then
  rm -rf "${ARCHIVE_PATH}"

  ARCHIVE_ACTIONS=(archive)
  if [[ "${DO_CLEAN}" -eq 1 ]]; then
    ARCHIVE_ACTIONS=(clean archive)
  fi

  echo "==> Archiving ${SCHEME} for generic/platform=iOS..."
  xcodebuild \
    -project "${PROJECT_PATH}" \
    -scheme "${SCHEME}" \
    -configuration "${CONFIGURATION}" \
    -destination "generic/platform=iOS" \
    -archivePath "${ARCHIVE_PATH}" \
    "${AUTH_ARGS[@]}" \
    "${ARCHIVE_ACTIONS[@]}"
else
  if [[ ! -d "${ARCHIVE_PATH}" ]]; then
    echo "Error: --skip-archive specified, but archive does not exist at ${ARCHIVE_PATH}" >&2
    exit 1
  fi
  echo "==> Reusing existing archive: ${ARCHIVE_PATH}"
fi

# Preflight sanity check: verify PrivacyInfo.xcprivacy exists in app & embedded extensions
echo "==> Verifying PrivacyInfo.xcprivacy in archived bundles..."
APP_BUNDLE="${ARCHIVE_PATH}/Products/Applications/Passline.app"
MISSING_PRIVACY=0
for bundle_path in \
  "${APP_BUNDLE}" \
  "${APP_BUNDLE}/PlugIns/PasslineShareExtension.appex" \
  "${APP_BUNDLE}/PlugIns/PasslineWidgets.appex"; do
  if [[ -d "${bundle_path}" ]]; then
    if [[ -f "${bundle_path}/PrivacyInfo.xcprivacy" ]]; then
      echo "    [OK] $(basename "${bundle_path}")/PrivacyInfo.xcprivacy"
    else
      echo "    [WARN] Missing PrivacyInfo.xcprivacy in $(basename "${bundle_path}")" >&2
      MISSING_PRIVACY=1
    fi
  fi
done
if [[ "${MISSING_PRIVACY}" -ne 0 ]]; then
  echo "Error: PrivacyInfo.xcprivacy missing from one or more bundles. Aborting before App Store Connect submission." >&2
  exit 1
fi

if [[ "${MODE}" == "validate" ]]; then
  rm -rf "${EXPORT_DIR}"
  mkdir -p "${EXPORT_DIR}"

  echo "==> Exporting signed App Store IPA locally..."
  xcodebuild -exportArchive \
    -archivePath "${ARCHIVE_PATH}" \
    -exportPath "${EXPORT_DIR}" \
    -exportOptionsPlist "${SCRIPT_DIR}/ExportOptions-export.plist" \
    "${AUTH_ARGS[@]}"

  IPA_PATH="$(find "${EXPORT_DIR}" -maxdepth 1 -name '*.ipa' | head -n 1)"
  if [[ -z "${IPA_PATH}" || ! -f "${IPA_PATH}" ]]; then
    echo "Error: Expected .ipa file not found in ${EXPORT_DIR}" >&2
    exit 1
  fi

  echo "==> Validating ${IPA_PATH} against App Store Connect..."
  xcrun altool --validate-app \
    -f "${IPA_PATH}" \
    -t ios \
    --apiKey "${ASC_KEY_ID}" \
    --apiIssuer "${ASC_ISSUER_ID}"

  echo "==> Validation SUCCEEDED."
  exit 0
fi

if [[ "${MODE}" == "upload" ]]; then
  if [[ "${USE_ALTOOL}" -eq 1 ]]; then
    rm -rf "${EXPORT_DIR}"
    mkdir -p "${EXPORT_DIR}"

    echo "==> Exporting signed App Store IPA locally..."
    xcodebuild -exportArchive \
      -archivePath "${ARCHIVE_PATH}" \
      -exportPath "${EXPORT_DIR}" \
      -exportOptionsPlist "${SCRIPT_DIR}/ExportOptions-export.plist" \
      "${AUTH_ARGS[@]}"

    IPA_PATH="$(find "${EXPORT_DIR}" -maxdepth 1 -name '*.ipa' | head -n 1)"
    if [[ -z "${IPA_PATH}" || ! -f "${IPA_PATH}" ]]; then
      echo "Error: Expected .ipa file not found in ${EXPORT_DIR}" >&2
      exit 1
    fi

    echo "==> Uploading ${IPA_PATH} via xcrun altool..."
    xcrun altool --upload-app \
      -f "${IPA_PATH}" \
      -t ios \
      --apiKey "${ASC_KEY_ID}" \
      --apiIssuer "${ASC_ISSUER_ID}"
  else
    rm -rf "${EXPORT_DIR}"
    mkdir -p "${EXPORT_DIR}"

    echo "==> Uploading archive directly via xcodebuild -exportArchive..."
    xcodebuild -exportArchive \
      -archivePath "${ARCHIVE_PATH}" \
      -exportPath "${EXPORT_DIR}" \
      -exportOptionsPlist "${SCRIPT_DIR}/ExportOptions.plist" \
      "${AUTH_ARGS[@]}"
  fi

  echo "==> Upload SUCCEEDED! Check App Store Connect -> TestFlight / Distribution for build processing."
fi
