<!-- AUTO-GENERATED from AGENTS.md — do not edit directly.
     Run `bash scripts/sync-agent-rules.sh` to regenerate. -->

---
description: Project conventions for AI Website Clone Template
alwaysApply: true
---
<!-- BEGIN:nuxt-agent-rules -->
# Nuxt 3 + Vite + Tailwind CSS v4 Guidelines

We are using Nuxt 3 (Vue 3) with Vite and Tailwind CSS v4.
- **Vite Plugin:** Tailwind v4 is integrated via `@tailwindcss/vite` plugin in `nuxt.config.ts`. Do not use PostCSS config.
- **Component Structure:** Single File Components (SFCs) in Vue 3 (Composition API `<script setup lang="ts">`). Use PascalCase components.
- **Styling:** Use Tailwind v4 class names. Use `cn()` utility from `~/lib/utils` for merging class lists.
<!-- END:nuxt-agent-rules -->

# NORI Corporate Shuttle, Fleet Dispatch & Billing Platform (`VnDriverZ`)

## 1. Monorepo Architecture (3 Apps + 1 Rust API Server)
- **`api-server/`** — Rust + Axum 0.8 + Tokio + SQLx + Neon PostgreSQL 16 (`40` tables, `47` indexes, `153` REST routes + WebSocket `/api/v1/ws/chat` + Chunked OTA `/releases/*`). Local `:8088` · Prod: `https://nori-api-server.onrender.com`.
- **`web-admin/`** — Nuxt 3 (Vue 3, Vite, TypeScript strict, Tailwind CSS v4, Nitro Edge `/api/translate` & `/api/tts`) for `R01` Operators & Accounting. Local `:3001` · Prod: `https://nori-web-admin.vercel.app`.
- **`customer-app/`** — Flutter (**NORI Booking**, `10` screens `SCR_CUS_001..010`) for `R03` Corporate Managers, `R04` Corporate Staff, and `R05` Individual Customers. Local `:3002` · Prod: `https://nori-booking-customer.vercel.app` & DeployGate.
- **`driver-app/`** — Flutter (**NORI Partner**, `7` screens `SCR_DRV_001..007`) for `R02` Drivers (3-step ODO execution, spacious Daily Working Report + `[📷🎤 Hỗ trợ]` Paper OCR & Vietnamese Voice STT popup). Local `:3003` · Prod: `https://nori-partner-driver.vercel.app` & DeployGate.
- **`docs/`** — Authoritative trilingual business specifications, 2x Retina architecture/swimlane diagrams (`docs/diagrams/`), and `.docx` / `.pptx` deliverables (index at `docs/BUSINESS_LOGIC_OVERVIEW.md`).

## 2. Project Skill Suite (Read On-Demand Instead of Re-Scanning Codebase)
Activate the matching skill in `.agents/skills/` before making changes so you do not have to re-read `docs/` or scan source trees repeatedly:
1. **`nori-domain-architecture`** (`.agents/skills/nori-domain-architecture/SKILL.md`) — Master business invariants (`R01..R05` RBAC, Auto-`R03` corporate init, personal customer isolation, `1:1` calendar ⇄ booking sync, 4-layer conflict engine, rolling 2M `FIXED` generation, `Σ(KM cuối − KM đầu)`, per-contract `24–23` billing + BU swap + 3-tier fuel norm, consolidated 3-party chat, 3-mode map gateway) + file locator.
2. **`nori-backend-rust-postgres`** (`.agents/skills/nori-backend-rust-postgres/SKILL.md`) — Zero-N+1 batch SQLx patterns (`= ANY($1)`), `schedule_mutation_lock`, `ensured_fixed_months` cache invalidation, `pwd_fp` live JWT guard, graceful SMTP/S3 fallbacks, and the 40-table schema cheatsheet.
3. **`nori-web-admin-nuxt`** (`.agents/skills/nori-web-admin-nuxt/SKILL.md`) — Vue SFC `<= 1,000` lines rule, zero `v-html` / zero `window.confirm` (`confirmNori` + batch delete), preserved `noriSpec.ts` `data-testid`s, strict `!h-[22px]` multi-column input alignment, and 1-page A4 zero-header/footer PDF / `.docx` / `.xlsx` exporters.
4. **`nori-mobile-flutter-apps`** (`.agents/skills/nori-mobile-flutter-apps/SKILL.md`) — Zero-third-party-plugin `MethodChannel('vn.nori.app/launcher')` (10 iOS/Android/Web capabilities including Vision OCR & Speech-to-Text), spacious `>= 52px` manual-first `DailyWorkingReportSheet` + `[📷🎤 Hỗ trợ]` popup, and Ahem-safe `Wrap` layouts.
5. **`nori-devops-release-ops`** (`.agents/skills/nori-devops-release-ops/SKILL.md`) — NVM Node v22 & Snap Flutter PATH bootstrap, 4-service local daemon management (`env -u NUXT_PUBLIC_API_BASE` on `:3001`), Vercel CLI deploys, DeployGate APK releases, and non-interactive GitHub/Render sync.

## 3. Core Code & Quality Guardrails
- **TypeScript & Vue Hygiene (`web-admin/`):** Strict TypeScript (`no any`), 2-space indentation, every `.vue` SFC **`<= 1,000` lines**, zero `v-html`, zero native `window.confirm` / `alert`, trilingual UI strings via `bi(vi, ja, en)`.
- **Rust Hygiene (`api-server/`):** Hold `schedule_mutation_lock` on schedule mutations, avoid N+1 SQL loops, return `SuccessEnvelope` / `ApiError` (`MSG-*`), keep `/health` at root.
- **Flutter Hygiene (`customer-app/` & `driver-app/`):** Keep hardware integrations inside `nori_transport_{io,web,stub}.dart` + native `AppDelegate.swift` / `MainActivity.kt` (`0` external hardware plugins); keep `flutter analyze` at `0` issues.
- **Customization Sync Commands:**
  - After editing `AGENTS.md`, run `bash scripts/sync-agent-rules.sh`.
  - After editing any skill in `.agents/skills/` or `.claude/skills/`, run `node scripts/sync-skills.mjs`.
