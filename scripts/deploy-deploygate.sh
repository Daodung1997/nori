#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# NORI Mobility — DeployGate Automated App Distribution Script
# Uploads both NORI Booking (Customer App) and NORI Partner (Driver App)
# to DeployGate and creates/updates shareable Tester Distribution Links + QR.
#
# Usage:
#   DEPLOYGATE_OWNER="<username_or_org>" \
#   DEPLOYGATE_API_KEY="<your_deploygate_api_key>" \
#   bash scripts/deploy-deploygate.sh [--rebuild]
# ==============================================================================

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
export PATH="$HOME/snap/flutter/common/flutter/bin:$HOME/flutter/bin:$HOME/.local/bin:/usr/local/bin:$PATH"

if [[ -f "$ROOT_DIR/.env.deploygate" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$ROOT_DIR/.env.deploygate"
  set +a
fi

OWNER="${DEPLOYGATE_OWNER:-daomanhdung101}"
API_KEY="${DEPLOYGATE_API_KEY:-}"
REBUILD=false
API_BASE_URL="${NORI_API_BASE:-https://nori-api-server.onrender.com/api/v1}"

for arg in "$@"; do
  case "$arg" in
    --rebuild)
      REBUILD=true
      ;;
  esac
done

if [[ -z "$API_KEY" ]]; then
  echo "❌ Thiếu DEPLOYGATE_API_KEY!"
  echo ""
  echo "Vui lòng lấy API Key từ https://deploygate.com/settings và chạy:"
  echo "  DEPLOYGATE_OWNER=\"<project_or_username>\" \\"
  echo "  DEPLOYGATE_API_KEY=\"<api_key_cua_ban>\" \\"
  echo "  bash scripts/deploy-deploygate.sh"
  exit 1
fi

# Auto-resolve DeployGate Workspace Project ID if OWNER is empty or a personal username in a Workspace-only account
RESOLVED_PROJECT="$(
  curl -sS -H "Authorization: Bearer ${API_KEY}" "https://deploygate.com/api/organizations" | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
    orgs = d.get("organizations") or []
    if orgs:
        print(orgs[0].get("name") or "")
except Exception:
    pass
'
)"

if [[ -z "$OWNER" && -n "$RESOLVED_PROJECT" ]]; then
  OWNER="$RESOLVED_PROJECT"
  echo "ℹ️  Tự động nhận diện DeployGate Project: ${OWNER}"
elif [[ -n "$RESOLVED_PROJECT" && "$OWNER" != "$RESOLVED_PROJECT" ]]; then
  echo "ℹ️  Tài khoản Workspace (${OWNER}) quản lý ứng dụng qua Project — sử dụng Project: ${RESOLVED_PROJECT}"
  OWNER="$RESOLVED_PROJECT"
fi

APP_VERSION="${APP_VERSION:-1.0.12}"
CUS_APK="$ROOT_DIR/api-server/releases/android/nori-booking-customer-v${APP_VERSION}.apk"
DRV_APK="$ROOT_DIR/api-server/releases/android/nori-partner-driver-v${APP_VERSION}.apk"

if [[ "$REBUILD" == "true" || ! -f "$CUS_APK" ]]; then
  echo "🔨 Đang build Release APK cho Customer App (NORI Booking)..."
  (
    cd "$ROOT_DIR/customer-app"
    flutter build apk --release --no-tree-shake-icons --dart-define="NORI_API_BASE=${API_BASE_URL}"
    mkdir -p "$(dirname "$CUS_APK")"
    cp build/app/outputs/flutter-apk/app-release.apk "$CUS_APK"
  )
fi

if [[ "$REBUILD" == "true" || ! -f "$DRV_APK" ]]; then
  echo "🔨 Đang build Release APK cho Driver App (NORI Partner)..."
  (
    cd "$ROOT_DIR/driver-app"
    flutter build apk --release --no-tree-shake-icons --dart-define="NORI_API_BASE=${API_BASE_URL}"
    mkdir -p "$(dirname "$DRV_APK")"
    cp build/app/outputs/flutter-apk/app-release.apk "$DRV_APK"
  )
fi

GIT_SHA="$(git rev-parse --short HEAD 2>/dev/null || echo 'local')"
BUILD_TIME="$(TZ=Asia/Ho_Chi_Minh date '+%Y-%m-%d %H:%M ICT')"

prune_old_deploygate_revisions() {
  local pkg_id="$1"
  local keep_count="${2:-2}"
  local json_file
  json_file="$(mktemp)"
  curl -sS -H "Authorization: Bearer ${API_KEY}" \
    "https://deploygate.com/api/users/${OWNER}/platforms/android/apps/${pkg_id}/binaries" > "$json_file" || true

  local revs
  revs="$(python3 - "$json_file" "$keep_count" <<'PY'
import json, sys
path, keep = sys.argv[1], int(sys.argv[2])
try:
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    entries = (data.get("results") or {}).get("entries") or []
    unprotected = sorted(
        [int(e["revision"]) for e in entries if not e.get("protected") and e.get("revision")],
        reverse=True,
    )
    for r in unprotected[keep:]:
        print(r)
except Exception:
    pass
PY
)"
  rm -f "$json_file"

  for rev in $revs; do
    curl -sS -X DELETE -H "Authorization: Bearer ${API_KEY}" \
      "https://deploygate.com/api/users/${OWNER}/platforms/android/apps/${pkg_id}/binaries/${rev}" >/dev/null || true
    echo "🧹 Đã dọn bản build cũ trên DeployGate: ${pkg_id} (rev #${rev})"
  done
}

prune_old_deploygate_revisions "com.vndriverz.nori.nori_customer" 2
prune_old_deploygate_revisions "com.vndriverz.nori.nori_driver" 2

upload_to_deploygate() {
  local label="$1"
  local file_path="$2"
  local dist_name="$3"
  local msg="$4"
  local note="$5"

  echo ""
  echo "🚀 Đang tải lên DeployGate: ${label} ($(du -h "$file_path" | cut -f1))..."

  local resp_file
  resp_file="$(mktemp)"

  local http_code
  http_code="$(
    curl -sS -o "$resp_file" -w "%{http_code}" \
      --url "https://deploygate.com/api/users/${OWNER}/apps" \
      -H "Authorization: Bearer ${API_KEY}" \
      -X POST \
      -F "file=@${file_path}" \
      --form-string "message=${msg}" \
      --form-string "distribution_name=${dist_name}" \
      --form-string "release_note=${note}"
  )"

  if [[ "$http_code" == "403" ]] && grep -qi "distribution count limit" "$resp_file" 2>/dev/null; then
    echo "ℹ️  Đã có sẵn kênh phân phối trên DeployGate (giới hạn gói Free) — cập nhật trực tiếp bản mới lên kênh hiện có..."
    http_code="$(
      curl -sS -o "$resp_file" -w "%{http_code}" \
        --url "https://deploygate.com/api/users/${OWNER}/apps" \
        -H "Authorization: Bearer ${API_KEY}" \
        -X POST \
        -F "file=@${file_path}" \
        --form-string "message=${msg}" \
        --form-string "release_note=${note}"
    )"
  fi

  python3 - "$label" "$http_code" "$resp_file" <<'PY'
import json, sys

label, status, path = sys.argv[1], int(sys.argv[2]), sys.argv[3]
with open(path, "r", encoding="utf-8", errors="replace") as f:
    raw = f.read()

try:
    data = json.loads(raw)
except Exception:
    print(f"❌ [{label}] HTTP {status}: Phản hồi không hợp lệ: {raw[:400]}")
    sys.exit(1)

if status >= 400 or data.get("error"):
    print(f"❌ [{label}] Lỗi từ DeployGate (HTTP {status}): {data.get('message') or data}")
    sys.exit(1)

res = data.get("results") or {}
app_url = "https://deploygate.com" + str(res.get("path") or "")
dist = res.get("distribution") or {}
dist_url = dist.get("url") or "(Mở trang quản trị DeployGate để bật Link Distribution)"

print(f"✅ [{label}] Upload thành công!")
print(f"   • Package ID       : {res.get('package_name')} (v{res.get('version_name')} · rev #{res.get('revision')})")
print(f"   • Trang quản trị   : {app_url}")
print(f"   • Link gửi Tester  : {dist_url}")
PY

  rm -f "$resp_file"
}

upload_to_deploygate \
  "NORI Booking — App Khách hàng (Android v${APP_VERSION})" \
  "$CUS_APK" \
  "nori-booking-customer-qa" \
  "NORI Booking Customer v${APP_VERSION} (${GIT_SHA} · ${BUILD_TIME})" \
  "Bản phát hành v${APP_VERSION} (Build 15 · ${BUILD_TIME}): Bảo mật phiên đăng nhập theo ngày (00:00 ICT) + mã hóa AES-256-GCM, chuẩn hóa ô nhập số định dạng xxx,xxx,xxx, và gắn sẵn 2 tài khoản test (R03 Quản lý phê duyệt & R04 Chuyên gia xe cố định) với lịch điều phối chuẩn không trùng chuyến."

upload_to_deploygate \
  "NORI Partner — App Tài xế (Android v${APP_VERSION})" \
  "$DRV_APK" \
  "nori-partner-driver-qa" \
  "NORI Partner Driver v${APP_VERSION} (${GIT_SHA} · ${BUILD_TIME})" \
  "Bản phát hành v${APP_VERSION} (Build 15 · ${BUILD_TIME}): Bảo mật phiên đăng nhập theo ngày (00:00 ICT) + mã hóa AES-256-GCM, chuẩn hóa ô nhập số ODO/chi phí xxx,xxx,xxx chặn nhập chữ, và gắn sẵn 2 tài khoản test (D01 HĐ cố định & D02 HĐ dùng chung) với lịch điều phối chuẩn không trùng chuyến."

echo ""
echo "🎉 Hoàn tất phát hành cả 2 ứng dụng lên DeployGate!"
