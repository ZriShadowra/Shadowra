<#
.SYNOPSIS
    uninstall-windows.ps1 — Remove the shadowra:// protocol from Windows
.NOTES
    Must be run as Administrator.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = "$env:ProgramFiles\Shadowra",
    [string]$ConfDir    = "$env:ProgramData\Shadowra"
)

$ErrorActionPreference = "Stop"

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Error "This uninstaller must be run as Administrator."
    exit 1
}

Write-Host "============================================"
Write-Host "  Shadowra Protocol Uninstaller (Windows)"
Write-Host "============================================"
Write-Host ""
Write-Host "This will remove all Shadowra protocol components."

$confirm = Read-Host "Continue? [y/N]"
if ($confirm -notmatch '^[Yy]$') {
    Write-Host "Aborted."
    exit 0
}

Write-Host ""

Write-Host "[1/4] Removing registry entries..."
$regBase = "HKLM:\SOFTWARE\Classes\shadowra"
if (Test-Path $regBase) {
    Remove-Item -Path $regBase -Recurse -Force
    Write-Host "  removed $regBase"
} else {
    Write-Host "  not found, skipping."
}

Write-Host "[2/4] Removing installed files..."
if (Test-Path $InstallDir) {
    Remove-Item -Path $InstallDir -Recurse -Force
    Write-Host "  removed $InstallDir"
}

Write-Host "[3/4] Removing configuration and data..."
if (Test-Path $ConfDir) {
    Remove-Item -Path $ConfDir -Recurse -Force
    Write-Host "  removed $ConfDir"
}

Write-Host "[4/4] Cleaning PATH..."
$machinePath = [Environment]::GetEnvironmentVariable("Path", "Machine")
if ($machinePath -like "*$InstallDir*") {
    $newPath = ($machinePath -split ';' | Where-Object { $_ -ne $InstallDir }) -join ';'
    [Environment]::SetEnvironmentVariable("Path", $newPath, "Machine")
    Write-Host "  removed $InstallDir from system PATH."
}

Write-Host ""
Write-Host "Uninstallation complete."
Write-Host "Note: user data in $env:USERPROFILE\.shadowra\ was NOT removed."
Write-Host "      Remove it manually if desired."
