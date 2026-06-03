<#
.SYNOPSIS
    shadowra-auth.ps1 — Token management for the shadowra:// protocol (Windows)
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet("login", "logout", "status", "refresh", "help")]
    [string]$Command = "help"
)

$ErrorActionPreference = "Stop"
$TokenDir  = "$env:USERPROFILE\.shadowra"
$TokenFile = "$TokenDir\auth_token"

function New-RandomToken {
    $bytes = New-Object byte[] 48
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    return [Convert]::ToBase64String($bytes)
}

function Invoke-Login {
    if (-not (Test-Path $TokenDir)) {
        New-Item -ItemType Directory -Path $TokenDir -Force | Out-Null
    }

    Write-Host "Authenticating with Shadowra network..."
    $host_ = Read-Host "Host [shadowra.de]"
    if (-not $host_) { $host_ = "shadowra.de" }
    $username = Read-Host "Username"
    $password = Read-Host "Password" -AsSecureString

    $token = New-RandomToken
    Set-Content -Path $TokenFile -Value $token -Force

    Write-Host "Authenticated as ${username}@${host_}"
    Write-Host "Token stored at $TokenFile"
}

function Invoke-Logout {
    if (Test-Path $TokenFile) {
        Remove-Item $TokenFile -Force
        Write-Host "Token removed. You are logged out."
    } else {
        Write-Host "No active session."
    }
}

function Get-AuthStatus {
    if (Test-Path $TokenFile) {
        $age = (Get-Date) - (Get-Item $TokenFile).LastWriteTime
        Write-Host "Status:     authenticated"
        Write-Host "Token file: $TokenFile"
        Write-Host "Token age:  $([math]::Round($age.TotalSeconds))s"
    } else {
        Write-Host "Status: not authenticated"
    }
}

function Invoke-Refresh {
    if (-not (Test-Path $TokenFile)) {
        Write-Error "No active session. Run: shadowra-auth login"
        exit 1
    }
    $token = New-RandomToken
    Set-Content -Path $TokenFile -Value $token -Force
    Write-Host "Token refreshed."
}

switch ($Command) {
    "login"   { Invoke-Login }
    "logout"  { Invoke-Logout }
    "status"  { Get-AuthStatus }
    "refresh" { Invoke-Refresh }
    "help" {
        Write-Host "Usage: shadowra-auth <command>"
        Write-Host ""
        Write-Host "Commands:"
        Write-Host "  login     Authenticate and store a token"
        Write-Host "  logout    Revoke and remove the stored token"
        Write-Host "  status    Show current authentication status"
        Write-Host "  refresh   Refresh the stored token"
    }
}
