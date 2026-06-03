<#
.SYNOPSIS
    install-windows.ps1 — Install & register the shadowra:// protocol on Windows
.DESCRIPTION
    Copies handler scripts and configuration to ProgramData/Program Files,
    registers the shadowra:// URL scheme in the Windows registry, and
    generates development TLS certificates.
.NOTES
    Must be run as Administrator.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = "$env:ProgramFiles\Shadowra",
    [string]$ConfDir    = "$env:ProgramData\Shadowra",
    [switch]$SkipCerts
)

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProtoRoot = Split-Path -Parent $ScriptDir

# ---------------------------------------------------------------------------
# Pre-flight
# ---------------------------------------------------------------------------
function Assert-Administrator {
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Error "This installer must be run as Administrator."
        exit 1
    }
}

# ---------------------------------------------------------------------------
# Directory setup
# ---------------------------------------------------------------------------
function Initialize-Directories {
    Write-Host "[1/6] Creating directories..."

    $dirs = @(
        $InstallDir,
        $ConfDir,
        "$ConfDir\certs",
        "$ConfDir\data",
        "$ConfDir\logs",
        "$env:USERPROFILE\.shadowra\cache"
    )
    foreach ($d in $dirs) {
        if (-not (Test-Path $d)) {
            New-Item -ItemType Directory -Path $d -Force | Out-Null
        }
    }
    Write-Host "  done."
}

# ---------------------------------------------------------------------------
# Install handler
# ---------------------------------------------------------------------------
function Install-Handler {
    Write-Host "[2/6] Installing protocol handler..."

    Copy-Item "$ProtoRoot\handlers\shadowra-handler.ps1" "$InstallDir\shadowra-handler.ps1" -Force

    $wrapperPath = "$InstallDir\shadowra-handler.cmd"
    @"
@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0shadowra-handler.ps1" %*
"@ | Set-Content -Path $wrapperPath -Encoding ASCII

    Write-Host "  handler   -> $InstallDir\shadowra-handler.ps1"
    Write-Host "  wrapper   -> $wrapperPath"
}

# ---------------------------------------------------------------------------
# Install configuration
# ---------------------------------------------------------------------------
function Install-Config {
    Write-Host "[3/6] Installing configuration..."

    Get-ChildItem "$ProtoRoot\conf\*.conf" | ForEach-Object {
        Copy-Item $_.FullName "$ConfDir\$($_.Name)" -Force
        Write-Host "  $($_.Name) -> $ConfDir\"
    }
}

# ---------------------------------------------------------------------------
# Generate dev certs
# ---------------------------------------------------------------------------
function New-DevCertificates {
    if ($SkipCerts) {
        Write-Host "[4/6] Skipping certificate generation (-SkipCerts)."
        return
    }

    Write-Host "[4/6] Generating development TLS certificates..."

    $certDir = "$ConfDir\certs"
    $caPath  = "$certDir\shadowra-ca.pem"

    if (Test-Path $caPath) {
        Write-Host "  certificates already exist, skipping."
        return
    }

    $opensslCmd = Get-Command openssl -ErrorAction SilentlyContinue
    if (-not $opensslCmd) {
        Write-Host "  WARN: openssl not found in PATH, skipping cert generation."
        Write-Host "        Install OpenSSL or provide certificates manually."
        return
    }

    & openssl req -x509 -newkey rsa:4096 -sha256 -days 3650 `
        -nodes -keyout "$certDir\shadowra-ca.key" `
        -out "$certDir\shadowra-ca.pem" `
        -subj "/CN=Shadowra Dev CA/O=Shadowra/C=US" 2>$null

    & openssl req -newkey rsa:2048 -nodes `
        -keyout "$certDir\server.key" `
        -out "$certDir\server.csr" `
        -subj "/CN=*.shadowra.net/O=Shadowra/C=US" 2>$null

    & openssl x509 -req -in "$certDir\server.csr" `
        -CA "$certDir\shadowra-ca.pem" `
        -CAkey "$certDir\shadowra-ca.key" `
        -CAcreateserial -out "$certDir\server.crt" `
        -days 825 -sha256 2>$null

    Remove-Item "$certDir\server.csr" -ErrorAction SilentlyContinue

    Write-Host "  CA and server certs generated in $certDir\"
}

# ---------------------------------------------------------------------------
# Registry: register shadowra:// protocol
# ---------------------------------------------------------------------------
function Register-Protocol {
    Write-Host "[5/6] Registering shadowra:// protocol in Windows registry..."

    $handlerCmd = "`"$InstallDir\shadowra-handler.cmd`" `"%1`""

    $regBase = "HKLM:\SOFTWARE\Classes\shadowra"

    if (-not (Test-Path $regBase)) { New-Item -Path $regBase -Force | Out-Null }
    Set-ItemProperty -Path $regBase -Name "(Default)" -Value "Shadowra Protocol"
    Set-ItemProperty -Path $regBase -Name "URL Protocol" -Value ""

    $iconKey = "$regBase\DefaultIcon"
    if (-not (Test-Path $iconKey)) { New-Item -Path $iconKey -Force | Out-Null }
    Set-ItemProperty -Path $iconKey -Name "(Default)" -Value "$InstallDir\shadowra-handler.cmd,0"

    $cmdKey = "$regBase\shell\open\command"
    if (-not (Test-Path $cmdKey)) { New-Item -Path $cmdKey -Force | Out-Null }
    Set-ItemProperty -Path $cmdKey -Name "(Default)" -Value $handlerCmd

    Write-Host "  registered: shadowra:// -> $handlerCmd"
}

# ---------------------------------------------------------------------------
# Add to PATH
# ---------------------------------------------------------------------------
function Add-ToPath {
    Write-Host "[6/6] Updating system PATH..."

    $machinePath = [Environment]::GetEnvironmentVariable("Path", "Machine")
    if ($machinePath -notlike "*$InstallDir*") {
        [Environment]::SetEnvironmentVariable("Path", "$machinePath;$InstallDir", "Machine")
        Write-Host "  added $InstallDir to system PATH."
    } else {
        Write-Host "  already in PATH."
    }
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
Write-Host "============================================"
Write-Host "  Shadowra Protocol Installer (Windows)"
Write-Host "============================================"
Write-Host ""

Assert-Administrator
Initialize-Directories
Install-Handler
Install-Config
New-DevCertificates
Register-Protocol
Add-ToPath

Write-Host ""
Write-Host "  Installation complete."
Write-Host ""
Write-Host "  Test with:  shadowra-handler shadowra://shadowra.de/app/dashboard"
Write-Host "  Config at:  $ConfDir\shadowra-protocol.conf"
Write-Host "  Logs at:    $ConfDir\logs\protocol.log"
Write-Host ""
Write-Host "  NOTE: You may need to restart your browser for the protocol to take effect."
