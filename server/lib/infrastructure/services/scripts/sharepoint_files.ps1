<#
.SYNOPSIS
  Lists a SharePoint folder, or uploads files into it, via Microsoft Graph.

.DESCRIPTION
  Invoked by GraphSharePointService
  (server/lib/infrastructure/services/graph_sharepoint_service.dart) for the
  Monthly Report screen's "Upload to SharePoint" step.

  Authenticates to Microsoft Graph with the same certificate-based app-only
  credentials as manage_app_role_assignment.ps1 / create_o365_mailbox.ps1
  (the "Shedbooks O365 Sync" app registration). Only
  Microsoft.Graph.Authentication is needed — every call goes through
  Invoke-MgGraphRequest, so no extra module has to be added to the image.

  That app registration must ADDITIONALLY be allowed to write to the site:
    * Recommended — Graph *application* permission `Sites.Selected` with
      admin consent, then a per-site 'write' grant for the app. Both are
      done by the setup script downloaded from the O365 Sync page (or the
      grant alone by grant_sharepoint_site_access.ps1 in this folder) —
      the grant cannot be made in the Azure Portal UI.
    * Simpler but tenant-wide — Graph application permission
      `Sites.ReadWrite.All` with admin consent (no per-site grant needed).

  Files go into the site's default document library ("Documents" /
  "Shared Documents"). Missing folders are created one level at a time.
  Every file uses an upload session (so files over Graph's 4 MB simple-PUT
  limit work) and replaces any existing file of the same name.

.PARAMETER ConfigPath
  Path to the JSON input file:
  { tenantId, appId, certificatePath, certificatePassword,
    siteUrl, folderPath, action, files }
  - siteUrl: https://<tenant>.sharepoint.com/sites/<name>
  - folderPath: folder under the library root, '/'-separated, already
    validated by SharePointPaths (no '..', no forbidden characters).
  - action: 'list' or 'upload'
  - files (upload only): [{ name, path }] — path is a local temp file.

.PARAMETER OutputPath
  Path to write the JSON results file to:
  - list:   { exists, webUrl, files: [{ name, webUrl, size, lastModified }] }
  - upload: { folderWebUrl, files: [{ name, webUrl }] }
#>
param(
    [Parameter(Mandatory = $true)]
    [string]$ConfigPath,

    [Parameter(Mandatory = $true)]
    [string]$OutputPath
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Graph = 'https://graph.microsoft.com/v1.0'
# Upload-session chunks must be a multiple of 320 KiB; 5 MiB = 16 x 320 KiB.
$ChunkSize = 320 * 1024 * 16

function Write-Result {
    param($Payload)
    Set-Content -Path $OutputPath -Value ($Payload | ConvertTo-Json -Depth 5) -Encoding utf8
}

function ConvertTo-GraphPath {
    param([string]$Path)
    ($Path -split '/' | Where-Object { $_ -ne '' } | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/'
}

function Test-NotFound {
    param($ErrorRecord)
    $response = $ErrorRecord.Exception.Response
    if ($response -and [int]$response.StatusCode -eq 404) { return $true }
    return ($ErrorRecord.Exception.Message -match 'itemNotFound|NotFound|404')
}

# Returns the driveItem at $Path (relative to the library root), or $null
# when it doesn't exist.
function Get-DriveItem {
    param([string]$DriveId, [string]$Path)
    try {
        return Invoke-MgGraphRequest -Method GET -Uri "$Graph/drives/$DriveId/root:/$(ConvertTo-GraphPath $Path)"
    }
    catch {
        if (Test-NotFound $_) { return $null }
        throw
    }
}

# Creates every missing folder along $Path and returns the final folder.
function Confirm-Folder {
    param([string]$DriveId, [string]$Path)
    $segments = @($Path -split '/' | Where-Object { $_ -ne '' })
    $current = ''
    $item = $null
    foreach ($segment in $segments) {
        $parent = $current
        $current = if ($current) { "$current/$segment" } else { $segment }
        $item = Get-DriveItem -DriveId $DriveId -Path $current
        if ($null -ne $item) {
            if (-not $item.folder) { throw "'$current' exists in SharePoint but is a file, not a folder" }
            continue
        }
        $childrenUri = if ($parent) {
            "$Graph/drives/$DriveId/root:/$(ConvertTo-GraphPath $parent):/children"
        } else {
            "$Graph/drives/$DriveId/root/children"
        }
        $body = @{ name = $segment; folder = @{}; '@microsoft.graph.conflictBehavior' = 'fail' } | ConvertTo-Json
        try {
            $item = Invoke-MgGraphRequest -Method POST -Uri $childrenUri -Body $body -ContentType 'application/json'
        }
        catch {
            # Created concurrently between the GET and the POST — re-read it.
            $item = Get-DriveItem -DriveId $DriveId -Path $current
            if ($null -eq $item) { throw "Could not create folder '$current': $($_.Exception.Message)" }
        }
    }
    return $item
}

function Send-File {
    param([string]$DriveId, [string]$FolderPath, [string]$Name, [string]$LocalPath)
    $target = ConvertTo-GraphPath "$FolderPath/$Name"
    $sessionBody = @{ item = @{ '@microsoft.graph.conflictBehavior' = 'replace' } } | ConvertTo-Json -Depth 3
    $session = Invoke-MgGraphRequest -Method POST `
        -Uri "$Graph/drives/$DriveId/root:/$($target):/createUploadSession" `
        -Body $sessionBody -ContentType 'application/json'
    $uploadUrl = $session.uploadUrl

    $bytes = [System.IO.File]::ReadAllBytes($LocalPath)
    $total = $bytes.Length
    $offset = 0
    $result = $null
    while ($offset -lt $total) {
        $length = [Math]::Min($ChunkSize, $total - $offset)
        $chunk = New-Object byte[] $length
        [Array]::Copy($bytes, $offset, $chunk, 0, $length)
        $end = $offset + $length - 1
        # The upload URL is pre-authenticated — it must NOT carry the Graph
        # bearer token, so this is a plain Invoke-RestMethod.
        $result = Invoke-RestMethod -Method PUT -Uri $uploadUrl -Body $chunk `
            -ContentType 'application/octet-stream' `
            -Headers @{ 'Content-Range' = "bytes $offset-$end/$total" }
        $offset += $length
    }
    return [ordered]@{ name = $result.name; webUrl = $result.webUrl }
}

$config = Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json

# Single funnel to stderr — see manage_app_role_assignment.ps1 for why this
# is [Console]::Error.WriteLine rather than Write-Error.
try {
    Import-Module Microsoft.Graph.Authentication -ErrorAction Stop

    $securePassword = ConvertTo-SecureString -String $config.certificatePassword -AsPlainText -Force
    $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2(
        $config.certificatePath, $securePassword,
        [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]::EphemeralKeySet)

    try {
        Connect-MgGraph -TenantId $config.tenantId -ClientId $config.appId -Certificate $cert -NoWelcome -ErrorAction Stop
    }
    catch {
        throw "Failed to connect to Microsoft Graph: $($_.Exception.Message)"
    }

    try {
        $siteUri = [Uri]$config.siteUrl
        try {
            $site = Invoke-MgGraphRequest -Method GET -Uri "$Graph/sites/$($siteUri.Host):$($siteUri.AbsolutePath)?`$select=id"
            $drive = Invoke-MgGraphRequest -Method GET -Uri "$Graph/sites/$($site.id)/drive?`$select=id"
        }
        catch {
            throw "Could not open SharePoint site '$($config.siteUrl)' — check the URL and that the app has been granted access to it (Sites.Selected + site grant, or Sites.ReadWrite.All): $($_.Exception.Message)"
        }
        $driveId = $drive.id

        switch ($config.action) {
            'list' {
                $folder = Get-DriveItem -DriveId $driveId -Path $config.folderPath
                if ($null -eq $folder) {
                    Write-Result ([ordered]@{ exists = $false; webUrl = $null; files = @() })
                    break
                }
                if (-not $folder.folder) { throw "'$($config.folderPath)' exists in SharePoint but is a file, not a folder" }
                $files = @()
                $uri = "$Graph/drives/$driveId/root:/$(ConvertTo-GraphPath $config.folderPath):/children?`$select=name,file,webUrl,size,lastModifiedDateTime&`$top=999"
                while ($uri) {
                    $page = Invoke-MgGraphRequest -Method GET -Uri $uri
                    $files += @($page.value | Where-Object { $_.file } | ForEach-Object {
                        [ordered]@{
                            name         = $_.name
                            webUrl       = $_.webUrl
                            size         = [long]$_.size
                            # Invoke-MgGraphRequest parses timestamps into
                            # DateTime; send ISO 8601 UTC, not the culture
                            # default ConvertTo-Json would emit.
                            lastModified = ([DateTime]$_.lastModifiedDateTime).ToUniversalTime().ToString('o')
                        }
                    })
                    $uri = $page.'@odata.nextLink'
                }
                Write-Result ([ordered]@{ exists = $true; webUrl = $folder.webUrl; files = @($files) })
            }
            'upload' {
                try {
                    $folder = Confirm-Folder -DriveId $driveId -Path $config.folderPath
                }
                catch {
                    throw "Could not create folder '$($config.folderPath)': $($_.Exception.Message)"
                }
                $uploaded = @()
                foreach ($file in $config.files) {
                    try {
                        $uploaded += Send-File -DriveId $driveId -FolderPath $config.folderPath -Name $file.name -LocalPath $file.path
                    }
                    catch {
                        throw "Could not upload '$($file.name)': $($_.Exception.Message)"
                    }
                }
                Write-Result ([ordered]@{ folderWebUrl = $folder.webUrl; files = @($uploaded) })
            }
            default {
                throw "Unknown action '$($config.action)' — expected 'list' or 'upload'"
            }
        }
    }
    finally {
        Disconnect-MgGraph -ErrorAction SilentlyContinue | Out-Null
    }
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
