<#
.SYNOPSIS
  One-off setup: lets the Shedbooks O365 Sync app registration write to ONE
  SharePoint site (for Monthly Report uploads), via Sites.Selected.

.DESCRIPTION
  The setup script downloaded from Shedbooks' O365 Sync page already does
  both steps below (when a SharePoint Site URL is set there) — this script
  is only for granting the site on its own, e.g. after switching sites.

  Run this once, by hand, as a SharePoint Administrator or Global
  Administrator — NOT by the server. It is the per-site half of the
  `Sites.Selected` permission model used by sharepoint_files.ps1:

    1. Azure Portal -> App registrations -> (Shedbooks O365 Sync app) ->
       API permissions -> Add a permission -> Microsoft Graph ->
       Application permissions -> Sites.Selected -> Add, then
       "Grant admin consent".
    2. Run this script, which grants that app 'write' on the given site.

  Sites.Selected on its own grants access to no site at all; this grant is
  what scopes it to the club's site, so the certificate can't touch any
  other SharePoint site in the tenant.

  Needs Microsoft.Graph.Authentication (Install-Module Microsoft.Graph.Authentication)
  and signs you in interactively with the delegated Sites.FullControl.All
  scope (needed only to create the grant).

.EXAMPLE
  ./grant_sharepoint_site_access.ps1 `
      -SiteUrl https://yourclub.sharepoint.com/sites/YourSite `
      -AppId 00000000-0000-0000-0000-000000000000
#>
param(
    [Parameter(Mandatory = $true)]
    [string]$SiteUrl,

    # Application (client) ID of the O365 Sync app registration — the
    # "Client ID" on Shedbooks' O365 Sync admin page.
    [Parameter(Mandatory = $true)]
    [string]$AppId,

    [string]$AppDisplayName = 'Shedbooks O365 Sync'
)

$ErrorActionPreference = 'Stop'
$Graph = 'https://graph.microsoft.com/v1.0'

Import-Module Microsoft.Graph.Authentication
# Process scope: keep the token in memory only — the default (CurrentUser)
# caches it in the macOS keychain, which prompts for the keychain password.
Connect-MgGraph -Scopes 'Sites.FullControl.All' -ContextScope Process -NoWelcome

try {
    $uri = [Uri]$SiteUrl.TrimEnd('/')
    $site = Invoke-MgGraphRequest -Method GET -Uri "$Graph/sites/$($uri.Host):$($uri.AbsolutePath)?`$select=id,displayName"
    Write-Host "Site: $($site.displayName) ($($site.id))"

    $existing = (Invoke-MgGraphRequest -Method GET -Uri "$Graph/sites/$($site.id)/permissions").value |
        Where-Object { $_.grantedToIdentitiesV2.application.id -contains $AppId -or $_.grantedToIdentities.application.id -contains $AppId }
    if ($existing) {
        Write-Host "App $AppId already has: $($existing.roles -join ', ') — nothing to do."
        return
    }

    $body = @{
        roles               = @('write')
        grantedToIdentities = @(@{ application = @{ id = $AppId; displayName = $AppDisplayName } })
    } | ConvertTo-Json -Depth 5
    $grant = Invoke-MgGraphRequest -Method POST -Uri "$Graph/sites/$($site.id)/permissions" -Body $body -ContentType 'application/json'
    Write-Host "Granted '$($grant.roles -join ', ')' on $SiteUrl to $AppId."
}
finally {
    Disconnect-MgGraph -ErrorAction SilentlyContinue | Out-Null
}
