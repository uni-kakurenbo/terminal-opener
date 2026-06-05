[CmdletBinding(SupportsShouldProcess)]
param(
    [string] $InstallDir = (Join-Path $env:USERPROFILE '.local' 'bin'),
    [switch] $Uninstall
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function Write-Step { param([string]$Msg) Write-Host "  $Msg"         -ForegroundColor Cyan    }
function Write-Ok   { param([string]$Msg) Write-Host "  [OK] $Msg"    -ForegroundColor Green   }
function Write-Warn { param([string]$Msg) Write-Host "  [!]  $Msg"    -ForegroundColor Yellow  }
function Write-Fail { param([string]$Msg) Write-Host "  [X]  $Msg"    -ForegroundColor Red     }

function Add-ToUserPath {
    param([string] $Dir)
    $current = [Environment]::GetEnvironmentVariable('PATH', 'User') ?? ''
    $parts   = $current -split ';' | Where-Object { $_ -ne '' }
    if ($Dir -notin $parts) {
        $new = ($parts + $Dir) -join ';'
        [Environment]::SetEnvironmentVariable('PATH', $new, 'User')
        $env:PATH = "$env:PATH;$Dir"   # update current session too
        return $true
    }
    return $false
}

function Remove-FromUserPath {
    param([string] $Dir)
    $current = [Environment]::GetEnvironmentVariable('PATH', 'User') ?? ''
    $parts   = $current -split ';' | Where-Object { $_ -ne '' -and $_ -ne $Dir }
    [Environment]::SetEnvironmentVariable('PATH', ($parts -join ';'), 'User')
}

# ---------------------------------------------------------------------------
# Uninstall
# ---------------------------------------------------------------------------
if ($Uninstall) {
    Write-Host "`nUninstalling terminal-opener..." -ForegroundColor Magenta

    $target = Join-Path $InstallDir 'fopen.exe'
    if (Test-Path $target) {
        Write-Step "Removing $target"
        if ($PSCmdlet.ShouldProcess($target, 'Remove file')) {
            Remove-Item $target -Force
            Write-Ok "Removed $target"
        }
    } else {
        Write-Warn "fopen.exe not found at $target — already uninstalled?"
    }

    Write-Step "Removing '$InstallDir' from user PATH (if present)"
    if ($PSCmdlet.ShouldProcess('User PATH', "Remove $InstallDir")) {
        Remove-FromUserPath -Dir $InstallDir
        Write-Ok "PATH updated"
    }

    Write-Host "`nUninstall complete.`n" -ForegroundColor Magenta
    return
}

# ---------------------------------------------------------------------------
# Install
# ---------------------------------------------------------------------------
Write-Host "`nInstalling terminal-opener..." -ForegroundColor Magenta

# 1. Locate fopen.ps1
$source = Join-Path $PSScriptRoot 'fopen.ps1'
if (-not (Test-Path $source)) {
    Write-Fail "fopen.ps1 not found next to install.ps1 ($PSScriptRoot)"
    exit 1
}

# 2. Ensure ps2exe is available
Write-Step "Checking for ps2exe module..."
if (-not (Get-Module -ListAvailable -Name ps2exe)) {
    Write-Step "ps2exe not found — installing from PSGallery (CurrentUser scope)..."
    if ($PSCmdlet.ShouldProcess('ps2exe', 'Install-Module')) {
        Install-Module -Name ps2exe -Scope CurrentUser -Force -AllowClobber
        Write-Ok "ps2exe installed"
    }
} else {
    Write-Ok "ps2exe is already installed"
}

Import-Module ps2exe -ErrorAction Stop

# 3. Create install directory if needed
if (-not (Test-Path $InstallDir)) {
    Write-Step "Creating install directory: $InstallDir"
    if ($PSCmdlet.ShouldProcess($InstallDir, 'Create directory')) {
        New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
        Write-Ok "Created $InstallDir"
    }
} else {
    Write-Step "Install directory: $InstallDir"
}

# 4. Compile fopen.ps1 -> fopen.exe
$exePath = Join-Path $InstallDir 'fopen.exe'
Write-Step "Compiling fopen.ps1 -> $exePath"
if ($PSCmdlet.ShouldProcess($exePath, 'Compile with ps2exe')) {
    Invoke-ps2exe `
        -inputFile  $source `
        -outputFile $exePath `
        -noConsole `
        -x64 `
        -ErrorAction Stop
    Write-Ok "Compiled fopen.exe"
}

# 5. Add install directory to user PATH
Write-Step "Updating user PATH..."
if ($PSCmdlet.ShouldProcess('User PATH', "Add $InstallDir")) {
    $added = Add-ToUserPath -Dir $InstallDir
    if ($added) {
        Write-Ok "Added '$InstallDir' to user PATH"
        Write-Warn "Restart your terminal (or fopen a new session) for PATH to take effect."
    } else {
        Write-Ok "'$InstallDir' is already in user PATH"
    }
}

Write-Host "`nInstallation complete!" -ForegroundColor Magenta
Write-Host "Usage:  fopen <App> [-ProcessName <name>] [Arguments]`n" -ForegroundColor White
