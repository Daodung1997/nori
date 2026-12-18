#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# NORI Mobility — iOS Ad-Hoc Signing Packager (Linux -> GitHub Actions macOS)
# Converts Apple's downloaded .cer + local private key into a macOS-Keychain
# compatible .p12 (-legacy) and generates ready-to-paste GitHub Actions Secrets
# for automated DeployGate iOS (.ipa) distribution.
# ==============================================================================

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SIGN_DIR="$ROOT_DIR/ios-signing"
KEY_FILE="$SIGN_DIR/nori_distribution.key"
CER_FILE="${1:-$SIGN_DIR/distribution.cer}"
CUS_PROV="${2:-$SIGN_DIR/customer_adhoc.mobileprovision}"
DRV_PROV="${3:-$SIGN_DIR/driver_adhoc.mobileprovision}"
P12_PASS="${IOS_P12_PASSWORD:-NoriIosDist2026}"

if [[ ! -f "$KEY_FILE" ]]; then
  echo "❌ Không tìm thấy khóa riêng $KEY_FILE!"
  exit 1
fi

# Auto-detect .cer file if user left Apple's default filename (e.g. ios_distribution.cer)
if [[ ! -f "$CER_FILE" ]]; then
  FOUND_CER="$(find "$SIGN_DIR" -maxdepth 1 -name "*.cer" | head -n 1 || true)"
  if [[ -n "$FOUND_CER" ]]; then
    CER_FILE="$FOUND_CER"
  else
    echo "❌ Thiếu file chứng chỉ Apple Distribution (.cer) trong $SIGN_DIR/"
    echo "   -> Hãy upload $SIGN_DIR/nori_apple_distribution.certSigningRequest lên Apple Developer,"
    echo "      tải file .cer về và đặt vào thư mục $SIGN_DIR/"
    exit 1
  fi
fi

if [[ ! -f "$CUS_PROV" ]]; then
  echo "❌ Thiếu file Provisioning Profile của App Khách hàng: $CUS_PROV"
  echo "   (Bundle ID: com.vndriverz.nori.noriCustomer)"
  exit 1
fi

if [[ ! -f "$DRV_PROV" ]]; then
  echo "❌ Thiếu file Provisioning Profile của App Tài xế: $DRV_PROV"
  echo "   (Bundle ID: com.vndriverz.nori.noriDriver)"
  exit 1
fi

PEM_FILE="$SIGN_DIR/distribution.pem"
P12_FILE="$SIGN_DIR/nori_distribution.p12"

if grep -q "BEGIN CERTIFICATE" "$CER_FILE"; then
  cp "$CER_FILE" "$PEM_FILE"
else
  openssl x509 -inform DER -in "$CER_FILE" -out "$PEM_FILE"
fi

openssl pkcs12 -export -legacy \
  -inkey "$KEY_FILE" \
  -in "$PEM_FILE" \
  -out "$P12_FILE" \
  -name "NORI Apple Distribution" \
  -passout "pass:${P12_PASS}"

DG_OWNER="daomanhdung101"
DG_KEY=""
if [[ -f "$ROOT_DIR/.env.deploygate" ]]; then
  # shellcheck disable=SC1091
  source "$ROOT_DIR/.env.deploygate"
  DG_OWNER="${DEPLOYGATE_OWNER:-daomanhdung101}"
  DG_KEY="${DEPLOYGATE_API_KEY:-}"
fi

encode_b64() {
  base64 < "$1" | tr -d '\r\n'
}

P12_B64="$(encode_b64 "$P12_FILE")"
CUS_B64="$(encode_b64 "$CUS_PROV")"
DRV_B64="$(encode_b64 "$DRV_PROV")"

OUT_TXT="$SIGN_DIR/GITHUB_SECRETS_READY.txt"
cat > "$OUT_TXT" <<EOF
================================================================================
NORI MOBILITY — GITHUB ACTIONS SECRETS FOR iOS DEPLOYGATE BUILD
Mở trang: https://github.com/Daodung1997/nori/settings/secrets/actions
Thêm 6 Repository Secrets dưới đây rồi nhấn Run workflow "Deploy iOS IPA to DeployGate":
================================================================================

1) Name : IOS_DIST_CERT_P12_BASE64
Value   :
${P12_B64}

2) Name : IOS_DIST_CERT_PASSWORD
Value   :
${P12_PASS}

3) Name : IOS_CUSTOMER_PROVISION_BASE64
Value   :
${CUS_B64}

4) Name : IOS_DRIVER_PROVISION_BASE64
Value   :
${DRV_B64}

5) Name : DEPLOYGATE_OWNER
Value   :
${DG_OWNER}

6) Name : DEPLOYGATE_API_KEY
Value   :
${DG_KEY:-<dien_api_key_deploygate>}
EOF

chmod 600 "$P12_FILE" "$OUT_TXT"
echo "✅ Đã đóng gói thành công chứng chỉ .p12 (chuẩn macOS Keychain) và tạo sẵn bộ GitHub Secrets tại:"
echo "   $OUT_TXT"
