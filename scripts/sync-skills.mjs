#!/usr/bin/env node

/**
 * Synchronizes all workspace skills across Antigravity (.agents/skills/) and
 * all supported AI coding platforms (.claude, .codex, .github, .cursor, .windsurf,
 * .gemini, .opencode, .augment, .continue, .amazonq).
 *
 * Sources of truth:
 *   1. .agents/skills/<skill-name>/SKILL.md (+ optional references/*)
 *   2. .claude/skills/clone-website/SKILL.md (legacy template skill)
 *
 * Usage: node scripts/sync-skills.mjs
 */

import {
  cpSync,
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  statSync,
  writeFileSync,
} from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');

function write(relPath, content) {
  const full = join(ROOT, relPath);
  mkdirSync(dirname(full), { recursive: true });
  writeFileSync(full, content, 'utf8');
  console.log(`  ✓ ${relPath}`);
}

function parseFrontmatter(raw, fallbackName) {
  const normalized = raw.replace(/\r\n/g, '\n');
  const match = normalized.match(/^---\n([\s\S]*?)\n---\n([\s\S]*)$/);
  if (!match) {
    throw new Error(`Invalid SKILL.md frontmatter for ${fallbackName}`);
  }
  const fm = match[1];
  const body = match[2];
  const nameMatch = fm.match(/^name:\s*(.+)$/m);
  const name = nameMatch ? nameMatch[1].trim().replace(/^['"]|['"]$/g, '') : fallbackName;

  let desc = '';
  const foldedMatch = fm.match(/^description:\s*>-\n((?:[ \t]+.+\n?)+)/m);
  if (foldedMatch) {
    desc = foldedMatch[1]
      .split('\n')
      .map((l) => l.trim())
      .filter(Boolean)
      .join(' ');
  } else {
    const inlineDesc = fm.match(/^description:\s*(.+)$/m);
    desc = inlineDesc ? inlineDesc[1].trim().replace(/^['"]|['"]$/g, '') : name;
  }
  const shortDesc = desc.length > 180 ? `${desc.slice(0, 177)}...` : desc;
  return { normalized, name, desc, shortDesc, body };
}

function collectSkills() {
  const discovered = new Map();

  const roots = [
    { dir: join(ROOT, '.agents', 'skills'), relPrefix: '.agents/skills' },
    { dir: join(ROOT, '.claude', 'skills'), relPrefix: '.claude/skills' },
  ];

  for (const { dir, relPrefix } of roots) {
    if (!existsSync(dir)) continue;
    for (const entry of readdirSync(dir).sort()) {
      if (discovered.has(entry)) continue;
      const skillDir = join(dir, entry);
      const skillMd = join(skillDir, 'SKILL.md');
      if (!statSync(skillDir).isDirectory() || !existsSync(skillMd)) continue;
      discovered.set(entry, {
        folderName: entry,
        sourceDir: skillDir,
        sourceRelMd: `${relPrefix}/${entry}/SKILL.md`,
        raw: readFileSync(skillMd, 'utf8'),
      });
    }
  }
  return [...discovered.values()];
}

const skills = collectSkills();
if (skills.length === 0) {
  console.error('Error: No SKILL.md files found in .agents/skills or .claude/skills');
  process.exit(1);
}

console.log(`Syncing ${skills.length} workspace skill(s) across all AI agent platforms...\n`);

for (const item of skills) {
  const { normalized, name, shortDesc, body } = parseFrontmatter(item.raw, item.folderName);
  const refsSrc = join(item.sourceDir, 'references');
  const hasRefs = existsSync(refsSrc) && statSync(refsSrc).isDirectory();

  const header =
    `<!-- AUTO-GENERATED from ${item.sourceRelMd} — do not edit directly.\n` +
    `     Run \`node scripts/sync-skills.mjs\` to regenerate. -->\n\n`;
  const noArgs = (text) => text.replace(/\$ARGUMENTS/g, 'the target input provided by the user');
  const escapedTomlDesc = shortDesc.replace(/\\/g, '\\\\').replace(/"/g, '\\"');

  console.log(`▸ Skill: ${name} (${item.sourceRelMd})`);

  // 1. Native SKILL.md directories (.agents, .claude, .codex, .github) + references/
  for (const targetRoot of ['.agents/skills', '.claude/skills', '.codex/skills', '.github/skills']) {
    const targetRel = `${targetRoot}/${name}/SKILL.md`;
    if (targetRel !== item.sourceRelMd) {
      write(targetRel, normalized);
    }
    if (hasRefs) {
      const targetRefs = join(ROOT, targetRoot, name, 'references');
      if (targetRefs !== refsSrc) {
        mkdirSync(targetRefs, { recursive: true });
        cpSync(refsSrc, targetRefs, { recursive: true });
      }
    }
  }

  // 2. Cursor command
  write(`.cursor/commands/${name}.md`, header + noArgs(body));

  // 3. Windsurf workflow
  write(`.windsurf/workflows/${name}.md`, header + noArgs(body));

  // 4. Gemini CLI TOML command
  const geminiBody = body.replace(/\$ARGUMENTS/g, '{{args}}').replace(/'''/g, "''\\'");
  write(
    `.gemini/commands/${name}.toml`,
    `# AUTO-GENERATED from ${item.sourceRelMd}\n` +
      `# Run \`node scripts/sync-skills.mjs\` to regenerate.\n\n` +
      `description = "${escapedTomlDesc}"\n` +
      `name = "${name}"\n\n` +
      `prompt = '''\n${geminiBody}\n'''\n`
  );

  // 5. OpenCode command
  write(`.opencode/commands/${name}.md`, `---\ndescription: "${escapedTomlDesc}"\n---\n${header}${body}`);

  // 6. Augment Code command
  write(`.augment/commands/${name}.md`, `---\ndescription: "${escapedTomlDesc}"\n---\n${header}${body}`);

  // 7. Continue command
  write(
    `.continue/commands/${name}.md`,
    `---\nname: ${name}\ndescription: "${escapedTomlDesc}"\ninvokable: true\n---\n${header}${body}`
  );

  // 8. Amazon Q agent definition
  write(
    `.amazonq/cli-agents/${name}.json`,
    JSON.stringify(
      {
        name,
        description: shortDesc,
        prompt: noArgs(body),
        fileContext: ['AGENTS.md', `.agents/skills/${name}/**`],
      },
      null,
      2
    ) + '\n'
  );
}

console.log(`\nDone! Synced ${skills.length} skill(s) across all platforms.`);
