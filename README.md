# Dotfiles

Personal settings, agent skills, Bitwarden-backed secrets, machine setup, and the `scarif` media server — cleanly separated, with **two everyday commands** so there is nothing to memorize.

## Everyday Workflow

```sh
# Pull & apply everything (handles Bitwarden login/unlock, missing vault items, dotfiles, and agent skills automatically)
dot apply

# Preview before applying (use --no-secrets or --no-skills to skip either)
dot diff

# Save app-side edits (Zed, Ghostty, Chatterino) and newly installed agent skills back to Git
dot capture
git diff
```

## Fresh Machine (macOS, Linux, Windows — No Homebrew Required)

```sh
# macOS / Linux (local clone)
./bootstrap.sh

# macOS / Linux (fresh machine)
curl -fsSL https://raw.githubusercontent.com/gempir/dotfiles/main/bootstrap.sh | bash

# Windows (PowerShell)
irm https://raw.githubusercontent.com/gempir/dotfiles/main/bootstrap.ps1 | iex
```

`bootstrap` installs `chezmoi` + the native-arch Bitwarden CLI (`bw`) into `~/.local/bin`, picks your machine profile, logs you into Bitwarden if enabled, creates any missing `dotfiles/*` Secure Notes automatically, previews the diff, and applies dotfiles + agent skills.

## Separate, Explicit Operations

```sh
dot packages install           # install missing Homebrew/Linux packages (never auto-upgrades)
dot system macos --dry-run     # preview macOS defaults before applying
dot media --check              # dry-run scarif media server Ansible playbook
dot doctor                     # check tools, config, and broken symlinks
```

## Layout

| Path | Responsibility |
|---|---|
| `bootstrap.sh` / `bootstrap.ps1` | Cross-platform bootstrap (macOS, Linux, Windows) into `~/.local/bin` |
| `bin/dot` | Single entry point (`apply`, `diff`, `capture`, `packages`, `system`, `media`) |
| `home/` | Personal dotfiles managed by [chezmoi](https://chezmoi.io/) (via `.chezmoiroot`) |
| `apps/chatterino/` | Allowlist adapter for Chatterino preferences (never touches `accounts` or window state) |
| `skills/` | Declarative agent skills manifest (`manifest.json`) synced via `npx skills` |
| `secrets/` | Bitwarden CLI (`bw`) schema & auto-login/unlock helper |
| `packages/` | Explicit install-only software lists (`Brewfile`, `Brewfile.work`, `linux.txt`) |
| `system/` | Deliberate OS-level preferences (`system/macos/defaults.sh`, `system/linux/setup.sh`) |
| `server/media/` | Isolated Ansible stack for the `scarif` media server |

More details: [`docs/bootstrap.md`](docs/bootstrap.md), [`secrets/README.md`](secrets/README.md), [`skills/README.md`](skills/README.md).
