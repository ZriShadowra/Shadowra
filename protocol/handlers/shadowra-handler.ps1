<#
.SYNOPSIS
    shadowra-handler.ps1 — Core URI handler for the shadowra:// protocol (Windows)
.DESCRIPTION
    Parses shadowra:// URIs, loads configuration, authenticates, and dispatches
    to the correct namespace handler. Designed to be registered as the OS-level
    protocol handler via the Windows registry.
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$Uri,

    [switch]$Version,
    [switch]$Help
)

$ErrorActionPreference = "Stop"
$ShadowraVersion = "1.0.0"

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------
$ConfDir   = if ($env:SHADOWRA_CONF_DIR) { $env:SHADOWRA_CONF_DIR } else { "$env:ProgramData\Shadowra" }
$DataDir   = if ($env:SHADOWRA_DATA_DIR) { $env:SHADOWRA_DATA_DIR } else { "$env:ProgramData\Shadowra\data" }
$CacheDir  = if ($env:SHADOWRA_CACHE_DIR) { $env:SHADOWRA_CACHE_DIR } else { "$env:USERPROFILE\.shadowra\cache" }
$LogFile   = if ($env:SHADOWRA_LOG) { $env:SHADOWRA_LOG } else { "$env:ProgramData\Shadowra\logs\protocol.log" }
$TokenFile = "$env:USERPROFILE\.shadowra\auth_token"

# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------
function Write-ShadowraLog {
    param([string]$Level, [string]$Message)
    $logDir = Split-Path $LogFile -Parent
    if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
    $ts = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    $entry = @{ ts = $ts; level = $Level; msg = $Message } | ConvertTo-Json -Compress
    Add-Content -Path $LogFile -Value $entry -ErrorAction SilentlyContinue
}

function Stop-ShadowraError {
    param([string]$Message)
    Write-ShadowraLog "error" $Message
    Write-Error "shadowra: error: $Message"
    exit 1
}

# ---------------------------------------------------------------------------
# URI parser
# ---------------------------------------------------------------------------
function Parse-ShadowraUri {
    param([string]$RawUri)

    if ($RawUri -notmatch '^shadowra://') {
        Stop-ShadowraError "not a shadowra:// URI: $RawUri"
    }

    $remainder = $RawUri -replace '^shadowra://', ''

    $fragment = ""
    if ($remainder -match '#(.+)$') {
        $fragment = $Matches[1]
        $remainder = $remainder -replace '#.+$', ''
    }

    $query = ""
    if ($remainder -match '\?(.+)$') {
        $query = $Matches[1]
        $remainder = $remainder -replace '\?.+$', ''
    }

    $parts = $remainder -split '/', 3
    $host_    = if ($parts.Length -ge 1 -and $parts[0]) { $parts[0] } else { "shadowra.de" }
    $ns       = if ($parts.Length -ge 2 -and $parts[1]) { $parts[1] } else { "app" }
    $resource = if ($parts.Length -ge 3 -and $parts[2]) { $parts[2] } else { "" }

    return @{
        Host      = $host_
        Namespace = $ns
        Resource  = $resource
        Query     = $query
        Fragment  = $fragment
    }
}

# ---------------------------------------------------------------------------
# Configuration loader
# ---------------------------------------------------------------------------
function Get-ShadowraConfig {
    $confFile = Join-Path $ConfDir "protocol.conf"
    $config = @{
        Port    = 7700
        TLS     = $true
        Timeout = 15000
    }

    if (Test-Path $confFile) {
        $content = Get-Content $confFile -Raw
        if ($content -match 'default_port\s*=\s*(\d+)') { $config.Port = [int]$Matches[1] }
        if ($content -match '(?m)^enabled\s*=\s*(true|false)') { $config.TLS = $Matches[1] -eq 'true' }
        if ($content -match 'timeout_ms\s*=\s*(\d+)') { $config.Timeout = [int]$Matches[1] }
    } else {
        Write-ShadowraLog "warn" "config not found at $confFile, using defaults"
    }

    return $config
}

# ---------------------------------------------------------------------------
# Auth
# ---------------------------------------------------------------------------
function Get-ShadowraToken {
    if (Test-Path $TokenFile) {
        return (Get-Content $TokenFile -Raw).Trim()
    }
    Write-ShadowraLog "warn" "no auth token found at $TokenFile"
    return ""
}

# ---------------------------------------------------------------------------
# HTTP helpers
# ---------------------------------------------------------------------------
function Build-ShadowraUrl {
    param([hashtable]$Parsed, [hashtable]$Config)

    $scheme = if ($Config.TLS) { "https" } else { "http" }
    $url = "${scheme}://$($Parsed.Host):$($Config.Port)/$($Parsed.Namespace)/$($Parsed.Resource)"
    if ($Parsed.Query) { $url += "?$($Parsed.Query)" }
    return $url
}

function Invoke-ShadowraRequest {
    param([string]$Url, [string]$Token, [int]$TimeoutMs)

    $headers = @{}
    if ($Token) { $headers["Authorization"] = "Bearer $Token" }

    $params = @{
        Uri             = $Url
        Headers         = $headers
        TimeoutSec      = [math]::Ceiling($TimeoutMs / 1000)
        UseBasicParsing = $true
    }
    return Invoke-WebRequest @params
}

# ---------------------------------------------------------------------------
# Namespace handlers
# ---------------------------------------------------------------------------
function Invoke-AppHandler {
    param([string]$Url)
    Write-ShadowraLog "info" "APP GET $Url"
    Start-Process $Url
}

function Invoke-ApiHandler {
    param([string]$Url, [string]$Token, [int]$TimeoutMs)
    Write-ShadowraLog "info" "API GET $Url"
    $response = Invoke-ShadowraRequest -Url $Url -Token $Token -TimeoutMs $TimeoutMs
    return $response.Content
}

function Invoke-StreamHandler {
    param([hashtable]$Parsed, [hashtable]$Config)
    $scheme = if ($Config.TLS) { "wss" } else { "ws" }
    $wsUrl = "${scheme}://$($Parsed.Host):$($Config.Port)/stream/$($Parsed.Resource)"
    if ($Parsed.Query) { $wsUrl += "?$($Parsed.Query)" }
    Write-ShadowraLog "info" "STREAM CONNECT $wsUrl"
    Write-Output "Stream endpoint: $wsUrl"
    Write-Output "(Use a WebSocket client to connect)"
}

function Invoke-FileHandler {
    param([string]$Url, [string]$Token, [int]$TimeoutMs, [string]$Resource)
    Write-ShadowraLog "info" "FILE GET $Url"
    $filename = Split-Path $Resource -Leaf
    if (-not $filename) { $filename = "download" }
    $dest = Join-Path $CacheDir $filename
    $destDir = Split-Path $dest -Parent
    if (-not (Test-Path $destDir)) { New-Item -ItemType Directory -Path $destDir -Force | Out-Null }

    $headers = @{}
    if ($Token) { $headers["Authorization"] = "Bearer $Token" }
    Invoke-WebRequest -Uri $Url -OutFile $dest -Headers $headers -TimeoutSec ([math]::Ceiling($TimeoutMs / 1000)) -UseBasicParsing
    return $dest
}

function Invoke-NodeHandler {
    param([string]$Url, [string]$Token, [int]$TimeoutMs)
    Write-ShadowraLog "info" "NODE GET $Url"
    $response = Invoke-ShadowraRequest -Url $Url -Token $Token -TimeoutMs $TimeoutMs
    return $response.Content
}

function Invoke-MeshHandler {
    param([string]$Url, [string]$Token, [int]$TimeoutMs)
    Write-ShadowraLog "info" "MESH GET $Url"
    $response = Invoke-ShadowraRequest -Url $Url -Token $Token -TimeoutMs $TimeoutMs
    return $response.Content
}

# ---------------------------------------------------------------------------
# Dispatch
# ---------------------------------------------------------------------------
function Invoke-ShadowraDispatch {
    param([hashtable]$Parsed, [hashtable]$Config, [string]$Token)

    $url = Build-ShadowraUrl -Parsed $Parsed -Config $Config

    switch ($Parsed.Namespace) {
        "app"    { Invoke-AppHandler -Url $url }
        "api"    { Invoke-ApiHandler -Url $url -Token $Token -TimeoutMs $Config.Timeout }
        "stream" { Invoke-StreamHandler -Parsed $Parsed -Config $Config }
        "file"   { Invoke-FileHandler -Url $url -Token $Token -TimeoutMs $Config.Timeout -Resource $Parsed.Resource }
        "node"   { Invoke-NodeHandler -Url $url -Token $Token -TimeoutMs $Config.Timeout }
        "mesh"   { Invoke-MeshHandler -Url $url -Token $Token -TimeoutMs $Config.Timeout }
        default  { Stop-ShadowraError "unknown namespace: $($Parsed.Namespace)" }
    }
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
if ($Version) {
    Write-Output "shadowra-handler $ShadowraVersion"
    exit 0
}

if ($Help) {
    Write-Output "Usage: shadowra-handler.ps1 <shadowra://uri>"
    Write-Output "       shadowra-handler.ps1 -Version"
    exit 0
}

if (-not $Uri) {
    Stop-ShadowraError "no URI provided. Usage: shadowra-handler.ps1 <shadowra://uri>"
}

$config = Get-ShadowraConfig
$token  = Get-ShadowraToken
$parsed = Parse-ShadowraUri -RawUri $Uri

Write-ShadowraLog "info" "handling $Uri -> host=$($parsed.Host) ns=$($parsed.Namespace) res=$($parsed.Resource)"
Invoke-ShadowraDispatch -Parsed $parsed -Config $config -Token $token
