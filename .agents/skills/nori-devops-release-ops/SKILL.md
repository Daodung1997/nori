---
name: nori-devops-release-ops
description: >-
  Principal DevOps & Release Operations runbook for NORI (VnDriverZ): managing the 4-service local stack
  (:8088 Rust API, :3001 Web Admin, :3002 Customer App, :3003 Driver App), deploying Web Admin and iOS/Android
  PWAs to Vercel Production, building & uploading Android APKs to DeployGate, and syncing GitHub/Render.
  Activate whenever starting local servers, running pre-release checks, or deploying any component.
---

# NORI DevOps, Local Stack & Production Release Skill

Use this runbook to build, run locally, and deploy all 4 NORI services cleanly without trial-and-error.

## 1. Toolchain PATH Bootstrap (Non-Interactive Linux Shells)

Non-interactive shells do not source `~/.bashrc` automatically. Prepend Node v22 (NVM) and Flutter (Snap) before invoking `npm`, `npx`, `vercel`, or `flutter`:

```bash
export PATH="$HOME/.nvm/versions/node/$(ls $HOME/.nvm/versions/node 2>/dev/null | grep '^v22' | tail -n 1)/bin:$HOME/snap/flutter/common/flutter/bin:$HOME/flutter/bin:$HOME/.local/bin:/usr/local/bin:$PATH"
```

---

## 2. Local 4-Service Development Stack (`:8088`, `:3001`, `:3002`, `:3003`)

| Service | Local URL | Command (Run as Background Daemon) | Critical Gotcha |
| :--- | :--- | :--- | :--- |
| **1. Rust API Server** | `http://localhost:8088` (`/health`) | `cd api-server && cargo build --bins && ./target/debug/nori-api-server` | Reads `api-server/.env` (`DATABASE_URL`). Health route is `/health`, NOT `/api/v1/health`. |
| **2. Web Admin (Nuxt 3)** | `http://localhost:3001` | `cd web-admin && npm run build && env -u NUXT_PUBLIC_API_BASE PORT=3001 HOST=0.0.0.0 node .output/server/index.mjs` | **MUST pass `env -u NUXT_PUBLIC_API_BASE`** so Nitro proxies `/api/v1/*` to `http://localhost:8088` instead of cloud Render! |
| **3. Customer App Web** | `http://localhost:3002` | `python3 -m http.server 3002 --directory customer-app/build/web-local` | Built with `--dart-define=NORI_API_BASE=http://localhost:8088/api/v1`. |
| **4. Driver App Web** | `http://localhost:3003` | `python3 -m http.server 3003 --directory driver-app/build/web-local` | Built with `--dart-define=NORI_API_BASE=http://localhost:8088/api/v1`. |

When restarting a running background daemon (`:3001` or `:8088`), kill the previous background task first so the TCP port is freed cleanly before starting the new process.

---

## 3. Pre-Release Full-Stack Quality Gate (`194+` Automated Tests)

Before deploying modified services, run only the affected quality gates (or all 4 for a full release):

1. **Rust API (`api-server`):** `cargo test --lib && cargo build --bins`
2. **Web Admin (`web-admin`):** `npm run typecheck && npx vitest run && npm run build`
3. **Customer App (`customer-app`):** `flutter analyze && flutter test`
4. **Driver App (`driver-app`):** `flutter analyze && flutter test`

---

## 4. Production Deployment Runbooks

### A. Web Admin & Nitro Edge APIs → Vercel (`https://nori-web-admin.vercel.app`)
- Linked via `web-admin/.vercel/project.json` (`nori-web-admin`). On cloud builds, `nuxt.config.ts` automatically targets `https://nori-api-server.onrender.com/api/v1`.
```bash
cd "/home/dungdao/Documents/Base Clone AI/VnDriverZ/web-admin"
vercel deploy --prod --yes
```

### B. Customer & Driver Mobile PWAs → Vercel (`nori-booking-customer`, `nori-partner-driver`)
- Both apps use `scripts/deploy-ios-pwa-vercel.sh`, which bakes `--dart-define="NORI_API_BASE=https://nori-api-server.onrender.com/api/v1"`, writes `no-cache` headers in `vercel.json`, and injects a self-unregistering `flutter_service_worker.js` so iOS Safari Add-to-Home-Screen users always get fresh code immediately:
```bash
bash "/home/dungdao/Documents/Base Clone AI/VnDriverZ/scripts/deploy-ios-pwa-vercel.sh"
```
*(Tip: If only `driver-app` changed and `customer-app` has zero `git diff`, you can build `driver-app/build/web-cloud` with the same `vercel.json` + service worker and run `vercel deploy driver-app/build/web-cloud --project nori-partner-driver --create-if-missing --prod --yes` to save ~40s.)*

### C. Android Release APKs → DeployGate (`project-jdwtu`)
- Credentials load automatically from repo-root `.env.deploygate` (`DEPLOYGATE_API_KEY`; workspace project auto-resolves to `project-jdwtu`).
- **Before building a new APK:** Increment the `+buildNumber` in `customer-app/pubspec.yaml` / `driver-app/pubspec.yaml` (e.g. `version: 1.0.12+14` → `1.0.12+15`) so Android PackageInstaller allows seamless in-place upgrades over installed builds, and update the release note in `scripts/deploy-deploygate.sh`.
- Output binaries in `api-server/releases/android/*.apk` are gitignored; `scripts/deploy-deploygate.sh` automatically prunes old unprotected DeployGate revisions (staying within Free plan quota) before uploading:
```bash
# Rebuild both APKs & upload:
bash "/home/dungdao/Documents/Base Clone AI/VnDriverZ/scripts/deploy-deploygate.sh" --rebuild

# Or if you already rebuilt only driver-app/build/app/outputs/flutter-apk/app-release.apk
# and copied it to api-server/releases/android/nori-partner-driver-v1.0.12.apk:
bash "/home/dungdao/Documents/Base Clone AI/VnDriverZ/scripts/deploy-deploygate.sh"
```

### D. Rust Backend (`api-server`) → Render via GitHub `origin/main`
- Render auto-deploys `https://nori-api-server.onrender.com` when commits land on `origin/main` (`https://github.com/Daodung1997/nori.git`).
- **Non-Interactive Git Push Rule:** Always prefix `git push` with `GIT_TERMINAL_PROMPT=0` so HTTPS remotes never block waiting for a terminal password prompt:
```bash
git status -s
git add -A && git commit -m "feat(<scope>): <concise summary>"
GIT_TERMINAL_PROMPT=0 git push origin main
```
*(If `GIT_TERMINAL_PROMPT=0 git push` fails due to interactive HTTPS credentials, inform the user that the commit is ready locally for `git push origin main` while Vercel & DeployGate deployments are already live.)*

---

## 5. Post-Deploy Smoke Verification

Always verify `HTTP 200` across all 4 production endpoints after deployment:

```bash
for url in \
  "https://nori-web-admin.vercel.app" \
  "https://nori-partner-driver.vercel.app" \
  "https://nori-booking-customer.vercel.app" \
  "https://nori-api-server.onrender.com/health"; do
  printf "%s  %s\n" "$(curl -sS -o /dev/null -w '%{http_code}' --max-time 20 "$url" || echo ERR)" "$url"
done
```
