# Machine Bootstrap & Migration Guide

The bootstrap scripts work on **macOS, Linux, and Windows** without requiring Homebrew (or Chocolatey/Scoop). They install `chezmoi` and the official Bitwarden CLI (`bw`) directly into `~/.local/bin`, initialize your machine profile, and preview changes before touching `$HOME`.

## 1. Fresh Machine (One-Liner)

### macOS & Linux
```sh
curl -fsSL https://raw.githubusercontent.com/gempir/dotfiles/main/bootstrap.sh | bash
```

Or from an existing local clone:
```sh
./bootstrap.sh              # installs chezmoi + bw, runs init + diff, prompts to apply
./bootstrap.sh --apply      # skip apply prompt
./bootstrap.sh --dry-run    # preview bootstrap actions without changing anything
./bootstrap.sh --no-bw      # skip Bitwarden CLI on throwaway/minimal machines
```

### Windows (PowerShell)
```powershell
irm https://raw.githubusercontent.com/gempir/dotfiles/main/bootstrap.ps1 | iex
```

Or from a local clone:
```powershell
.\bootstrap.ps1             # installs chezmoi + bw into $HOME\.local\bin, runs init + diff
.\bootstrap.ps1 -Apply      # skip apply prompt
.\bootstrap.ps1 -DryRun     # preview without changing anything
```

On Windows, only Windows-relevant configs (such as Chatterino2 under `%APPDATA%\Chatterino2\Settings`) are applied; Unix dotfiles are automatically ignored via `home/.chezmoiignore.tmpl`.

## 2. Machine Profile (`~/.config/chezmoi/chezmoi.toml`)

`bootstrap` runs `dot init` once per machine and prompts for:
- `profile`: `personal`, `work`, or `minimal`
- `git.name` / `git.email`
- `apps.chatterino`: whether to manage Chatterino on this machine
- `secrets.bitwarden`: leave `false` for instant offline `dot diff`/`dot apply` (sync secrets explicitly with `dot secrets apply`), or `true` to include Bitwarden secrets in every apply

`bootstrap.sh` symlinks `~/.local/bin/dot`, so `dot` works from anywhere immediately.

## 3. Set Up Bitwarden Secrets

```sh
bw login
dot secrets bootstrap       # creates empty Secure Note placeholders if missing
dot secrets status          # verify login + expected items
dot secrets migrate-vault   # optional: migrate legacy Ansible Vault secrets
dot secrets diff
dot secrets apply
```

See [`secrets/README.md`](../secrets/README.md) for the exact item and field names.

## 4. Sync Agent Skills

```sh
dot skills status
dot skills sync --dry-run
dot skills sync
```

## 5. Software & OS Defaults (Explicit, Separate From Bootstrap)

```sh
# Install missing software (bootstraps Homebrew on macOS only if you run this)
dot packages install          # add --work on work Macs

# Preview and apply OS defaults
dot system macos --dry-run
dot system macos              # user-level defaults
dot system macos --with-sudo  # include pmset / timezone / loginwindow / UIKit cursor flag
```

## 6. Windows Optional OpenSSH Server Setup

```powershell
Get-WindowsCapability -Name OpenSSH.Server* -Online | Add-WindowsCapability -Online
Set-Service -Name sshd -StartupType Automatic -Status Running
```
