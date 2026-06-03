<#
.SYNOPSIS
    ShadowraUri.psm1 — URI construction and validation utilities (PowerShell module)
.DESCRIPTION
    Import with: Import-Module .\ShadowraUri.psm1
#>

$Script:ValidNamespaces = @("app", "api", "stream", "file", "node", "mesh")

function New-ShadowraUri {
    [CmdletBinding()]
    param(
        [string]$Host_     = "shadowra.de",
        [string]$Namespace = "app",
        [string]$Resource  = "",
        [string]$Query     = "",
        [string]$Fragment  = ""
    )

    $uri = "shadowra://${Host_}/${Namespace}"
    if ($Resource) { $uri += "/$Resource" }
    if ($Query)    { $uri += "?$Query" }
    if ($Fragment) { $uri += "#$Fragment" }
    return $uri
}

function Test-ShadowraUri {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Uri)

    return $Uri -match '^shadowra://[a-zA-Z0-9._-]+(/[a-zA-Z0-9._/-]*)?'
}

function Get-ShadowraUriHost {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Uri)

    $remainder = $Uri -replace '^shadowra://', ''
    return ($remainder -split '/')[0]
}

function Get-ShadowraUriNamespace {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Uri)

    $remainder = $Uri -replace '^shadowra://', ''
    $parts = $remainder -split '/'
    if ($parts.Length -ge 2) { return $parts[1] } else { return "app" }
}

function Test-ShadowraNamespace {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Namespace)

    return $Script:ValidNamespaces -contains $Namespace
}

Export-ModuleMember -Function New-ShadowraUri, Test-ShadowraUri, Get-ShadowraUriHost, Get-ShadowraUriNamespace, Test-ShadowraNamespace
