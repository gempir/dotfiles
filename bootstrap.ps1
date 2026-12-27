<#
.SYNOPSIS
    Cross-machine Windows bootstrap for dotfiles (chezmoi + Bitwarden CLI).
    Installs standalone binaries into $HOME\.local\bin without requiring
    Homebrew, Chocolatey, or Scoop.

.EXAMPLE
    .\bootstrap.ps1
    .\bootstrap.ps1 -Apply
    irm https://raw.githubusercontent.com/gempir/dotfiles/main/bootstrap.ps1 | iex
#>
[CmdletBinding()]
param(
    [switch]$Apply,
    [switch]$NoBw,
    [switch]$DryRun,
    [string]$Dir = ""
)

$ErrorActionPreference = "Stop"

$RepoUrl  = if ($env:DOTFILES_REPO_URL) { $env:DOTFILES_REPO_URL } else { "https://github.com/gempir/dotfiles.git" }
$LocalBin = Join-Path $HOME ".local\bin"

function Write-Step($Message) {
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Ensure-LocalBinOnPath {
    if (-not (Test-Path $LocalBin)) {
        if ($DryRun) {
            Write-Host "[dry-run] New-Item -ItemType Directory -Path $LocalBin"
        } else {
            New-Item -ItemType Directory -Force -Path $LocalBin | Out-Null
        }
    }

    if ($env:Path -notlike "*$LocalBin*") {
        $env:Path = "$LocalBin;$env:Path"
    }

    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($userPath -notlike "*$LocalBin*") {
        if ($DryRun) {
            Write-Host "[dry-run] Add $LocalBin to User PATH"
        } else {
            $newPath = if ([string]::IsNullOrEmpty($userPath)) { $LocalBin } else { "$LocalBin;$userPath" }
            [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
            Write-Step "Added $LocalBin to your User PATH"
        }
    }
}

function Resolve-DotfilesDir {
    if (-not [string]::IsNullOrWhiteSpace($Dir)) {
        return $Dir
    }
    if ($PSScriptRoot -and (Test-Path (Join-Path $PSScriptRoot ".chezmoiroot"))) {
        return $PSScriptRoot
    }
    return (Join-Path $HOME "dev\dotfiles")
}

function Ensure-GitAndPython {
    $hasWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue)

    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        if ($hasWinget) {
            Write-Step "Installing Git via winget..."
            if ($DryRun) { Write-Host "[dry-run] winget install -e --id Git.Git" }
            else { winget install -e --id Git.Git --accept-package-agreements --accept-source-agreements }
        } else {
            throw "Git is not installed and winget is unavailable. Install Git from https://git-scm.com/download/win and re-run."
        }
    }

    if (-not (Get-Command python -ErrorAction SilentlyContinue) -and -not (Get-Command py -ErrorAction SilentlyContinue)) {
        if ($hasWinget) {
            Write-Step "Installing Python 3 via winget (needed for Chatterino allowlist adapter)..."
            if ($DryRun) { Write-Host "[dry-run] winget install -e --id Python.Python.3.12" }
            else { winget install -e --id Python.Python.3.12 --accept-package-agreements --accept-source-agreements }
        } else {
            Write-Warning "Python 3 not found. Install Python 3 from https://www.python.org/downloads/ if you use Chatterino settings sync."
        }
    }
}

function Ensure-Repo($DotfilesDir) {
    if ((Test-Path (Join-Path $DotfilesDir ".git")) -and (Test-Path (Join-Path $DotfilesDir ".chezmoiroot"))) {
        Write-Step "Using existing dotfiles repo at $DotfilesDir"
        return
    }
    if (Test-Path $DotfilesDir) {
        throw "Target directory $DotfilesDir already exists and is not this dotfiles repo."
    }

    Write-Step "Cloning $RepoUrl -> $DotfilesDir"
    if ($DryRun) {
        Write-Host "[dry-run] git clone $RepoUrl $DotfilesDir"
        return
    }
    $parent = Split-Path -Parent $DotfilesDir
    if (-not (Test-Path $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    git clone $RepoUrl $DotfilesDir
}

function Ensure-Chezmoi {
    if (Get-Command chezmoi -ErrorAction SilentlyContinue) {
        Write-Step "chezmoi already installed ($((Get-Command chezmoi).Source))"
        return
    }

    Write-Step "Installing chezmoi into $LocalBin..."
    if ($DryRun) {
        Write-Host "[dry-run] Install chezmoi via https://get.chezmoi.io/ps1 into $LocalBin"
        return
    }
    $installer = Invoke-RestMethod -Uri "https://get.chezmoi.io/ps1"
    & ([ScriptBlock]::Create($installer)) -b $LocalBin
}

function Ensure-BitwardenCli {
    if ($NoBw) {
        Write-Step "Skipping Bitwarden CLI (-NoBw)"
        return
    }
    if (Get-Command bw -ErrorAction SilentlyContinue) {
        Write-Step "Bitwarden CLI already installed ($((Get-Command bw).Source))"
        return
    }

    $url = "https://vault.bitwarden.com/download/?app=cli&platform=windows"
    Write-Step "Installing Bitwarden CLI into $LocalBin..."
    if ($DryRun) {
        Write-Host "[dry-run] Download $url and extract bw.exe -> $LocalBin"
        return
    }

    $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("bw-install-" + [System.Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null
    try {
        $zipPath = Join-Path $tmpDir "bw.zip"
        Invoke-WebRequest -Uri $url -OutFile $zipPath
        Expand-Archive -Path $zipPath -DestinationPath $tmpDir -Force
        Move-Item -Path (Join-Path $tmpDir "bw.exe") -Destination (Join-Path $LocalBin "bw.exe") -Force
    } finally {
        Remove-Item -Recurse -Force $tmpDir -ErrorAction SilentlyContinue
    }
}

Ensure-LocalBinOnPath
$DotfilesDir = Resolve-DotfilesDir
Ensure-GitAndPython
Ensure-Repo $DotfilesDir
Ensure-Chezmoi
Ensure-BitwardenCli

if ($DryRun) {
    Write-Host "[dry-run] chezmoi init --source $DotfilesDir"
    Write-Host "[dry-run] chezmoi --source $DotfilesDir diff"
    if ($Apply) { Write-Host "[dry-run] chezmoi --source $DotfilesDir apply" }
    exit 0
}

$chezmoiConfig = Join-Path $HOME ".config\chezmoi\chezmoi.toml"
if (-not (Test-Path $chezmoiConfig)) {
    Write-Step "Initializing machine profile..."
    chezmoi init --source $DotfilesDir
}

# If Bitwarden secrets are enabled, log in / unlock automatically once
if ((Get-Command bw -ErrorAction SilentlyContinue) -and -not $NoBw) {
    $data = chezmoi --source $DotfilesDir data | ConvertFrom-Json
    if ($data.secrets.bitwarden -eq $true) {
        $bwStatus = (bw status | ConvertFrom-Json).status
        if ($bwStatus -eq "unauthenticated") {
            Write-Step "Bitwarden is not logged in — starting 'bw login'..."
            $env:BW_SESSION = (bw login --raw)
        } elseif ($bwStatus -eq "locked" -and -not $env:BW_SESSION) {
            Write-Step "Unlocking Bitwarden vault..."
            $env:BW_SESSION = (bw unlock --raw)
        }
        bw sync | Out-Null
    }
}

Write-Step "Previewing changes (chezmoi diff)..."
chezmoi --source $DotfilesDir diff

if ($Apply) {
    Write-Step "Applying dotfiles..."
    chezmoi --source $DotfilesDir apply
} else {
    $reply = Read-Host "Apply these dotfiles now? [y/N]"
    if ($reply -match '^[Yy]$') {
        chezmoi --source $DotfilesDir apply
    } else {
        Write-Step "Skipped apply. Review anytime with 'chezmoi diff' and run 'chezmoi apply'."
    }
}

Write-Step "Bootstrap complete!"
