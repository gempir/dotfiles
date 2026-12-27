# Secrets Management with Bitwarden CLI (`bw`)

All secrets live in Bitwarden and are **never committed to Git**.

## Why Secure Notes + Custom Fields?

Chezmoi has built-in Bitwarden CLI (`bw`) template functions (`bitwarden`, `bitwardenFields`). Storing secrets in **Secure Notes** and **Custom Fields** works on every Bitwarden tier (Free, Premium, and self-hosted Vaultwarden) without needing paid file attachments.

## Required Bitwarden Items

Create these Secure Notes in Bitwarden (or run `dot secrets bootstrap` after `bw login`):

### 1. `dotfiles/shell-secrets` (Secure Note)
- **Purpose:** Environment variables synced to `~/.config/zsh/secrets.zsh` (`0600`).
- **Custom Fields (Hidden or Text):** Add any env var you want exported in zsh, e.g.:
  - `OPENAI_API_KEY`
  - `ANTHROPIC_API_KEY`
  - `CONTEXT7_API_KEY`

### 2. `dotfiles/ssh-ansible-gempir` (Secure Note)
- **Purpose:** Private SSH key synced to `~/.ssh/id_ed25519_ansible_gempir` (`0600`) and used by `server/media/run.sh`.
- **Notes:** Full OpenSSH private key contents.

### 3. `dotfiles/media-server` (Secure Note)
- **Purpose:** Runtime secrets for `server/media` (`scarif`) Docker stacks.
- **Custom Fields (Hidden):**
  - `email_user`
  - `email_password`
  - `cf_tunnel_token`
  - `mcp_obsidian_api_key`
  - `openai_api_key` *(optional)*
  - `anthropic_api_key` *(optional)*

## One-Time Setup on a Machine

`./bootstrap.sh` (macOS/Linux) or `.\bootstrap.ps1` (Windows) installs the Bitwarden CLI (`bw`) directly into `~/.local/bin` with no Homebrew required. Then log in:

```sh
bw login
```

Chezmoi is configured with `[bitwarden] unlock = "auto"` in `~/.config/chezmoi/chezmoi.toml`, so it automatically prompts to unlock when needed.

To avoid unlocking Bitwarden during everyday non-secret `dot diff` / `dot apply` runs, `secrets.bitwarden` defaults to `false` per machine. You have two workflows:

1. **On-demand (recommended):** Keep `secrets.bitwarden = false` for instant offline `dot diff` / `dot apply`, and run `dot secrets diff` / `dot secrets apply` whenever you want to sync secret files.
2. **Always-on:** Set `secrets.bitwarden = true` in `~/.config/chezmoi/chezmoi.toml` (or during `dot init`) so `dot apply` includes secrets automatically.

## Session Caching (No Repeated Password Prompts)

When `dot apply`, `dot diff`, or `dot media` unlocks Bitwarden, `secrets/bw-helper.sh` automatically caches `BW_SESSION` in your OS keyring:

- **macOS:** Login Keychain (`security`, stored via stdin — never in plaintext or process arguments)
- **Linux:** Secret Service (`secret-tool`, when installed)

Subsequent runs across any terminal tab or window reuse the cached session without asking for your master password.

- Default expiry: **7 days** (`DOT_BW_SESSION_TTL=604800`; set `0` for no auto-expiry, or `DOT_BW_KEYCHAIN=0` to disable caching).
- Lock and wipe the cached session anytime:
  ```sh
  dot secrets lock
  ```

## Migrating Existing Ansible Vault Secrets

Once logged in to `bw`, run:

```sh
dot secrets migrate-vault
```

After verifying `dot secrets status` and `dot media check`, you can remove `server/media/files/ssh/id_ed25519_ansible_gempir.vault` and `server/media/vars/vault.legacy.yml`.
