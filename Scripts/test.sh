#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_PATH=""
SKIP_BUILD=0
PASS_THROUGH_ARGS=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app)
      APP_PATH="$2"
      SKIP_BUILD=1
      shift 2
      ;;
    --skip-build)
      SKIP_BUILD=1
      shift
      ;;
    --case|--filter)
      if [[ $# -lt 2 ]]; then
        echo "missing value for $1" >&2
        exit 2
      fi
      PASS_THROUGH_ARGS+=("$1" "$2")
      shift 2
      ;;
    --static-only|--list)
      SKIP_BUILD=1
      PASS_THROUGH_ARGS+=("$1")
      shift
      ;;
    --smoke-only)
      PASS_THROUGH_ARGS+=("$1")
      shift
      ;;
    *)
      echo "unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

cd "${ROOT_DIR}"

CMD=(python3 "${ROOT_DIR}/Tests/run_functional_tests.py" --root "${ROOT_DIR}")
if [[ -n "${APP_PATH}" ]]; then
  CMD+=(--app "${APP_PATH}")
fi
if [[ ${#PASS_THROUGH_ARGS[@]} -gt 0 ]]; then
  CMD+=("${PASS_THROUGH_ARGS[@]}")
fi

if [[ "${SKIP_BUILD}" -eq 0 ]]; then
  NEEDS_BUILD="$("${CMD[@]}" --needs-build)"
  if [[ "${NEEDS_BUILD}" == "yes" ]]; then
    ICON_SCRIPT="${ROOT_DIR}/Scripts/generate_icon_assets.py"
    ICNS_PATH="${ROOT_DIR}/Resources/SnapMarkIcon.icns"
    STATUS_ICON_PATH="${ROOT_DIR}/Resources/StatusIcon.png"
    MASTER_ICON_PATH="${ROOT_DIR}/Resources/SnapMarkIcon-1024.png"

    if [[ ! -f "${ICNS_PATH}" || ! -f "${STATUS_ICON_PATH}" || ! -f "${MASTER_ICON_PATH}" || "${ICON_SCRIPT}" -nt "${ICNS_PATH}" ]]; then
      python3 "${ICON_SCRIPT}"
      iconutil -c icns "${ROOT_DIR}/Resources/SnapMarkIcon.iconset" -o "${ICNS_PATH}"
    fi
    swift build
  fi
fi

"${CMD[@]}"
