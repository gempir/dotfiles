# Dotfiles

Personal settings, Bitwarden-backed secrets, agent skills, and the `scarif` media Docker Compose stack — managed by [chezmoi](https://chezmoi.io/) on macOS and Linux with zero Homebrew or Ansible dependencies.

## Fresh Machine

```sh
curl -fsSL https://raw.githubusercontent.com/gempir/dotfiles/main/bootstrap.sh | bash
```

Or from a local clone: `./bootstrap.sh` (installs `chezmoi` + native-arch `bw` into `~/.local/bin`, links global `dotf`, creates your profile, previews diff, and applies).

## Everyday Commands

```sh
dot apply    # unlock Bitwarden (cached 7d in Keychain), apply dotfiles, sync agent skills (+ docker compose on media profile)
dot diff     # preview pending dotfiles & agent skill changes (--no-secrets / --no-skills available)
dot status   # list managed dotfiles, skills, and repo state
dotf capture  # pull Zed, Ghostty, Chatterino, and newly installed agent skills back into Git
dotf macos    # apply modern macOS defaults (--dry-run / --with-sudo)
```

## Profiles (`~/.config/chezmoi/chezmoi.toml`)

- **`personal`**: personal macOS / Linux desktop
- **`work`**: enables work Git identity (`~/.gitconfig-check24`), `MOEBEL_CODE`, `RUN_GITHOOKS`, and Jira branch prompt trimming
- **`media`**: runs directly on the Mac Mini (`scarif`) — renders `~/docker/compose.yml` + `~/docker/.env` (`0600` from Bitwarden) and brings up the containers on `dotf apply`
- **`minimal`**: base shell/git/ssh only

## Bitwarden Items (Secure Notes)

- `dotfiles/shell-secrets`: Custom Fields -> `~/.config/zsh/secrets.zsh` (`0600`)
- `dotfiles/ssh-ansible-gempir`: Notes -> `~/.ssh/id_ed25519_ansible_gempir` (`0600`)
- `dotfiles/media-server`: Custom Fields (`email_user`, `email_password`, `cf_tunnel_token`, `mcp_obsidian_api_key`, optional `openai_api_key`, `anthropic_api_key`) -> `~/docker/.env` (`0600` on `media` profile)

Session caching uses macOS Keychain / Linux `secret-tool` (default TTL 7 days via `DOT_BW_SESSION_TTL`). Clear anytime with `dotf secrets lock`.

## Layout

| Path | Responsibility |
|---|---|
| `bootstrap.sh` | Standalone macOS/Linux installer (`chezmoi` + `bw` into `~/.local/bin`) |
| `bin/dotf` | Global CLI (`~/.local/bin/dotf`) |
| `home/` | Managed dotfiles (`.chezmoiroot`), including global `~/.agents/AGENTS.md` (symlinked to Claude, Codex, OpenCode, Gemini, Pi) and `home/docker/` for `media` |
| `apps/chatterino/` | Allowlist adapter for Chatterino preferences (accounts & default hotkeys stay local) |
| `skills/` | Declarative agent skills manifest (`manifest.json`) synced via `npx skills` |
| `secrets/bw-helper.sh` | Bitwarden auto-login/unlock + OS Keychain session cache |
| `system/macos/defaults.sh` | Minimal modern macOS defaults |
