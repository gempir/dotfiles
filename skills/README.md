# Agent Skills Management

Agent skills are managed **declaratively** via [`skills/manifest.json`](manifest.json) and synced across machines using [`npx skills`](https://skills.sh/) into the canonical `~/.agents/skills/` directory (and linked to all configured agents: Claude Code, Codex, Cursor, OpenCode, Zed, Gemini CLI, Antigravity CLI, Pi).

## Why a Manifest Instead of Committing `~/.agents/skills/`?

- Third-party skills stay clean upstream references instead of vendored copies bloating your dotfiles repo.
- Your own reusable skills already live cleanly in `gempir/skills` and install the exact same way.
- `~/.agents/.skill-lock.json` is an auto-generated machine cache full of timestamps and hashes — `manifest.json` captures only your **intent** (skill name, source repo, target agents).
- Every machine gets the exact same skills linked to the exact same agents (preventing drift where a skill is linked to Codex but missing from Claude Code).

## Everyday Workflow

```sh
# See what's in sync, drifted, missing, or untracked on this machine
dot skills status

# Install a new skill normally with `npx skills add <owner/repo> --skill <name> -g`, then capture it:
dot skills capture
git diff skills/manifest.json

# On another machine (after `git pull`), install missing skills & fix agent links:
dot skills sync

# Preview without changing anything:
dot skills sync --dry-run

# Remove skills you deleted from manifest.json:
dot skills sync --prune

# Check or apply upstream updates explicitly:
dot skills check
dot skills update
```

## Private / Dotfile-Local Skills

If you ever want a private skill that shouldn't live in a public GitHub repo, place it at `skills/local/<skill-name>/SKILL.md`. `dot skills sync` automatically symlinks it into `~/.agents/skills/<skill-name>` (and `~/.claude/skills/<skill-name>`).
