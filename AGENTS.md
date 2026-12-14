<!-- BEGIN:nuxt-agent-rules -->
# Nuxt 3 + Vite + Tailwind CSS v4 Guidelines

We are using Nuxt 3 (Vue 3) with Vite and Tailwind CSS v4.
- **Vite Plugin:** Tailwind v4 is integrated via `@tailwindcss/vite` plugin in `nuxt.config.ts`. Do not use PostCSS config.
- **Component Structure:** Single File Components (SFCs) in Vue 3 (Composition API `<script setup lang="ts">`). Use PascalCase components.
- **Styling:** Use Tailwind v4 class names. Use `cn()` utility from `~/lib/utils` for merging class lists.
<!-- END:nuxt-agent-rules -->

# Website Reverse-Engineer Template (Nuxt 3)

## What This Is
A reusable template for reverse-engineering any website into a clean, modern Nuxt 3 + Vite codebase using AI coding agents. The Nuxt 3 + Vue 3 + Tailwind v4 base is pre-scaffolded — just run `/clone-website <url1> [<url2> ...]`.

## Tech Stack
- **Framework:** Nuxt 3 (Vue 3, Vite, TypeScript strict)
- **UI:** Radix Vue primitives + Tailwind CSS v4, `cn()` utility
- **Icons:** Lucide Vue Next (default — will be replaced/supplemented by extracted SVGs)
- **Styling:** Tailwind CSS v4 with oklch design tokens (integrated via `@tailwindcss/vite`)
- **Deployment:** Vercel / Netlify / Node

## Commands
- `npm run dev` — Start dev server
- `npm run build` — Production build
- `npm run lint` — ESLint check
- `npm run typecheck` — TypeScript check
- `npm run check` — Run lint + typecheck + build

## Code Style
- TypeScript strict mode, no `any`
- Named exports/PascalCase components, camelCase utils
- Tailwind utility classes, no inline styles
- 2-space indentation
- Responsive: mobile-first

## Design Principles
- **Pixel-perfect emulation** — match the target's spacing, colors, typography exactly
- **No personal aesthetic changes during emulation phase** — match 1:1 first, customize later
- **Real content** — use actual text and assets from the target site, not placeholders
- **Beauty-first** — every pixel matters

## Project Structure
```
src/
  pages/            # Nuxt routes
  components/       # Vue components
    ui/             # shadcn-vue/Radix primitives
    icons/          # Extracted SVG icons as Vue components
  layouts/          # Nuxt layouts
  assets/
    css/
      globals.css   # Tailwind v4 configuration & styles
  lib/
    utils.ts        # cn() utility
  types/            # TypeScript interfaces
  composables/      # Custom Vue composables
public/
  images/           # Downloaded images from target site
  videos/           # Downloaded videos from target site
  seo/              # Favicons, OG images, webmanifest
docs/
  research/         # Inspection output (design tokens, components, layout)
  design-references/ # Screenshots and visual references
scripts/            # Asset download scripts
```

## MOST IMPORTANT NOTES
- When launching Claude Code agent teams, ALWAYS have each teammate work in their own worktree branch and merge everyone's work at the end, resolving any merge conflicts smartly since you are basically serving the orchestrator role and have full context to our goals, work given, work achieved, and desired outcomes.
- After editing `AGENTS.md`, run `bash scripts/sync-agent-rules.sh` to regenerate platform-specific instruction files.
- After editing `.claude/skills/clone-website/SKILL.md`, run `node scripts/sync-skills.mjs` to regenerate the skill for all platforms.

@docs/research/INSPECTION_GUIDE.md
