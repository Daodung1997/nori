---
name: nori-web-admin-nuxt
description: >-
  Staff Frontend & Print/OpenXML engineering playbook for NORI Web Admin (web-admin/ — Nuxt 3, Vue 3,
  Tailwind CSS v4, TypeScript strict). Activate whenever building or editing Vue pages/components,
  dispatch 30-day matrices, wide multi-column forms (/contracts/form, /customers/form), custom confirm modals,
  or A4 PDF Print / OpenXML .docx / .xlsx billing report exporters.
---

# NORI Web Admin Engineering Skill (`web-admin` · Nuxt 3 + Vue 3 + Tailwind v4)

Follow these enforced rules whenever editing `web-admin/`. When working on PDF print or OpenXML `.docx`/`.xlsx` billing exports, read [references/print-docx-xlsx-anti-overflow.md](./references/print-docx-xlsx-anti-overflow.md).

## 1. Automated CI & Vitest Hygiene Gates (Hard Limits)

1. **Max `1,000` Lines per `.vue` SFC (`tests/componentsAndRoutes.spec.ts` & `tests/securityHardening.spec.ts`):**
   - Every `.vue` file under `web-admin/src/` MUST stay **`<= 1,000` lines** (`content.split('\n').length <= 1000`).
   - Extract DTO interfaces, payload builders, and pure calculation helpers into `src/lib/*Helpers.ts` (e.g., `contractFormHelpers.ts`), or extract domain sub-panels into `src/components/<domain>/`.
2. **Security & Browser Dialog Bans (`tests/securityHardening.spec.ts`):**
   - **Zero `v-html=`** anywhere in `.vue` files (XSS gate).
   - **Zero `window.confirm(` / `alert(`:** Always use NORI's minimalist custom confirm composable (`confirmNori` -> `NoriConfirmDialog` / `ConfirmDeleteModal`) and support checkbox multi-select batch deletion (`POST /.../batch-delete` or `batch-cancel`).
3. **TypeScript Strict & Tailwind v4 Conventions:**
   - `<script setup lang="ts">` with PascalCase components, **zero `any`**, 2-space indentation, no inline `style="..."` when Tailwind classes suffice.
   - Tailwind v4 runs via `@tailwindcss/vite` in `nuxt.config.ts` (`src/assets/css/globals.css`) — never add a `postcss.config.*`. Use `cn()` from `~/lib/utils` for class merging.
4. **Preserve Spec `data-testid` Contracts (`src/data/noriSpec.ts`):**
   - Never rename, delete, or duplicate `data-testid` attributes across active DOM nodes (e.g., `src/pages/contracts/form.vue` is statically checked by `componentsAndRoutes.spec.ts` for `data-testid="msg_auto_gen_monthly"` and `'Lưu & Sinh lịch tháng'`).
   - Bilingual/Trilingual UI strings must always wrap `bi(vi, ja, en)` from `useNori()`.
5. **Standard Formatted Numeric Inputs (`NoriNumberInput.vue` + `src/lib/numberInputFormat.ts`):**
   - Never use raw `<input type="number">` for money, Km, ODO, norms, seats, or fees. Always use `<NoriNumberInput v-model="..." />` (`allow-decimal` for fuel norms/km, `:thousand-grouping="false"` for ports/days/build numbers, `string-model empty-as="empty"` for required string-backed money fields). It blocks letters on `keydown`/IME/paste, formats `xxx,xxx,xxx` with mid-string caret preservation & smooth Backspace/Delete over commas, and emits clean unformatted numbers to `v-model`.

---

## 2. Layout, Multi-Column Alignment & Matrix UX Standards

1. **Wide Low-Scroll Workspace Forms (e.g. `/contracts/form`):**
   - Use wide desktop containers (`nr-page max-w-[1860px]`) with a sticky top workspace header (`sticky top-[54px] z-30`) holding the title, summary chips, `Quay lại`, and primary `Lưu` CTA so operators never have to scroll to save.
   - **Strict Input Row & Column Alignment (Zero Staggered Inputs):**
     - Whenever placing quick-fill tags (`.nr-field-tag`) beside field labels inside multi-column grids, lock every label/header container to **1 fixed line**:
       ```html
       <div class="field-head !h-[22px] !min-h-[22px] !flex-nowrap">
         <label class="truncate">...</label>
         <button type="button" class="nr-field-tag shrink-0 ...">...</button>
       </div>
       ```
       and single labels to `<label class="!h-[22px] !min-h-[22px] flex items-center truncate">`.
     - Keep consecutive sub-cards on the **exact same column count (`md:grid-cols-3 gap-x-3.5`) and identical horizontal padding (`p-3.5`)** so vertical column edges align 1:1 from top to bottom.

2. **Dispatch 30-Day Matrix & Available Pool (`/dispatch`):**
   - Unified 30-Day Matrix offers **4 fast views only**: `mat_veh` (By Vehicle), `mat_drv` (By Driver), `mat_cus` (By Customer), and `mat_acc` (By Customer Account, grouped contiguously by parent company) — **never** re-add an unpaginated `"View All"` mode.
   - Unified Available Pool toggles strictly between **2 separate views** (*Available Vehicles* OR *Available Drivers* — never stacked together).
   - Both matrices use a **single sticky top horizontal mirror scrollbar** (bottom native scrollbar hidden), soft mint/sky card tinting for `CONFIRMED` trips, direct cell deletion with `confirmNori`, quick date range presets (`T2–T6`, `T2–T7`, `Cả tuần`, `Đến cuối tháng` + exclude VN holidays), and pink/red highlighting for Sundays & Vietnam Public Holidays (`src/lib/vnHolidays.ts`, `2024–2030`).

3. **Billing Reports (`/billing-reports`):**
   - Two view-mode tabs: **Customer & Sub-Account View** (Templates 1, 2, 3; `Request of Payment` strictly per-contract) and **Driver View** (Templates 2 & 3 only).
   - All 3 templates render in **monochrome accounting-paper Read-Only mode** (no colorful dashboards or inline editing on report sheets).

---

## 3. Verification & Local Preview Commands

```bash
# Always prepend Node v22 from NVM in non-interactive shells
export PATH="$HOME/.nvm/versions/node/$(ls $HOME/.nvm/versions/node 2>/dev/null | grep '^v22' | tail -n 1)/bin:$PATH"
cd "/home/dungdao/Documents/Base Clone AI/VnDriverZ/web-admin"

# 1. Full quality gate (Typecheck + 20 Vitest suites + Production Nitro build)
npm run typecheck && npx vitest run && npm run build

# 2. Preview locally on :3001 pointing to local Rust API (:8088)
# IMPORTANT: unset NUXT_PUBLIC_API_BASE so Nitro proxies to localhost:8088 instead of Render!
env -u NUXT_PUBLIC_API_BASE PORT=3001 HOST=0.0.0.0 node .output/server/index.mjs
```
