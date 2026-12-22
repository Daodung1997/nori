#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
if [ -s "$NVM_DIR/nvm.sh" ]; then
  # shellcheck disable=SC1090
  . "$NVM_DIR/nvm.sh"
fi
export PATH="$HOME/snap/flutter/common/flutter/bin:$HOME/flutter/bin:$HOME/.local/bin:/usr/local/bin:$PATH"

API_BASE="${NORI_CLOUD_API_BASE:-https://nori-api-server.onrender.com/api/v1}"
CUSTOMER_PROJECT="${CUSTOMER_VERCEL_PROJECT:-nori-booking-customer}"
DRIVER_PROJECT="${DRIVER_VERCEL_PROJECT:-nori-partner-driver}"

write_vercel_config() {
  local target_dir="$1"
  cat > "${target_dir}/vercel.json" <<'EOF'
{
  "$schema": "https://openapi.vercel.sh/vercel.json",
  "cleanUrls": true,
  "headers": [
    {
      "source": "/(index\\.html|manifest\\.json|flutter_service_worker\\.js|flutter_bootstrap\\.js|version\\.json|main\\.dart\\.js)",
      "headers": [
        {
          "key": "Cache-Control",
          "value": "public, max-age=0, must-revalidate"
        }
      ]
    },
    {
      "source": "/assets/(FontManifest\\.json|AssetManifest.*|fonts/.*)",
      "headers": [
        {
          "key": "Cache-Control",
          "value": "public, max-age=0, must-revalidate"
        }
      ]
    },
    {
      "source": "/icons/(.*)",
      "headers": [
        {
          "key": "Cache-Control",
          "value": "public, max-age=86400"
        }
      ]
    }
  ],
  "rewrites": [
    {
      "source": "/(.*)",
      "destination": "/index.html"
    }
  ]
}
EOF
}

deploy_app() {
  local app_dir="$1"
  local project_name="$2"
  local label="$3"
  local out_dir="${ROOT_DIR}/${app_dir}/build/web-cloud"

  echo ""
  echo "============================================================"
  echo "📦 [1/2] Building ${label} (${app_dir}) -> ${API_BASE}"
  echo "============================================================"
  rm -rf "${out_dir}"
  (
    cd "${ROOT_DIR}/${app_dir}"
    flutter build web --release \
      --pwa-strategy=none \
      --no-tree-shake-icons \
      --dart-define="NORI_API_BASE=${API_BASE}" \
      -o "${out_dir}"
  )
  write_vercel_config "${out_dir}"
  cat > "${out_dir}/flutter_service_worker.js" <<'SWEOF'
self.addEventListener('install', (e) => { self.skipWaiting(); });
self.addEventListener('activate', (e) => {
  e.waitUntil((async () => {
    const keys = await caches.keys();
    await Promise.all(keys.map((k) => caches.delete(k)));
    await self.registration.unregister();
    const clients = await self.clients.matchAll({ type: 'window' });
    for (const c of clients) { c.navigate(c.url); }
  })());
});
SWEOF

  echo "🚀 [2/2] Deploying ${label} to Vercel project: ${project_name}"
  npx --yes vercel deploy "${out_dir}" \
    --project "${project_name}" \
    --create-if-missing \
    --prod \
    --yes
}

deploy_app "customer-app" "${CUSTOMER_PROJECT}" "NORI Booking (Customer iOS/Android PWA)"
deploy_app "driver-app" "${DRIVER_PROJECT}" "NORI Partner (Driver iOS/Android PWA)"

echo ""
echo "✅ Both NORI iOS/Mobile PWAs have been deployed to Vercel Production!"
