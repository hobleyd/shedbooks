<#
.SYNOPSIS
  Changes the name, email address and sign-in address of a member's existing
  tenant account, keeping the old address as an alias.

.DESCRIPTION
  Invoked by ExchangeOnlineMailboxService.renameMailbox for the "Rename O365
  mailbox" action on the Members screen.

  Everything is looked up and checked before anything is changed. Then:
   1. Exchange: Set-Mailbox -EmailAddresses makes the new address primary
      and keeps every existing address as an alias, so mail sent to the old
      one still arrives. -EmailAddresses replaces the whole list, so the
      existing addresses (including non-SMTP ones such as SIP) are passed
      back in.
   2. Graph: Update-MgUser changes the sign-in address (UPN) and the names.
      Set-User can't change a UPN in Exchange Online. The account is
      addressed by object id, which a rename doesn't change.

  Safe to run again: a mailbox is found by any of its addresses, so a
  retry after step 2 failed, or a run after somebody renamed the account in
  the admin center, still finds it and finishes the job.

  Uses permissions the app registration already has for creating mailboxes:
  Graph User.ReadWrite.All, and Exchange "Mail Recipients". Entra may refuse
  to let an app rename an account that holds an administrator role; that is
  reported as "sign_in_failed".

  Update-MgUser's parameters were checked against Microsoft.Graph.Users
  2.40.0 (the version pinned in the Dockerfile). Set-Mailbox -EmailAddresses
  follows Microsoft's reference and has NOT been run against a live tenant.

.PARAMETER ConfigPath
  Path to the JSON input file:
  { tenantId, appId, certificatePath, certificatePassword,
    currentAddress, newAddress, firstName, lastName }

.PARAMETER OutputPath
  Path to write the JSON results file to: { status, detail }
  `status` is one of:
   - "renamed"        - everything was changed.
   - "not_found"      - no mailbox has `currentAddress`; nothing changed.
   - "address_in_use" - `detail` names who has `newAddress`; nothing changed.
   - "sign_in_failed" - the email address changed, but the sign-in address
                        and names didn't; `detail` says why.
  A non-zero exit code means the session failed; the error says at which step.
#>
param(
    [Parameter(Mandatory = $true)]
    [string]$ConfigPath,

    [Parameter(Mandatory = $true)]
    [string]$OutputPath
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Write-Result {
    param([string]$Status, [string]$Detail = $null)
    $json = [ordered]@{ status = $Status; detail = $Detail } | ConvertTo-Json
    Set-Content -Path $OutputPath -Value $json -Encoding utf8
}

$config = Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json
$newAddress = $config.newAddress

# Same load and connection order as create_o365_mailbox.ps1.
Import-Module Microsoft.Graph.Authentication -ErrorAction Stop
Import-Module Microsoft.Graph.Users -ErrorAction Stop
Import-Module ExchangeOnlineManagement -ErrorAction Stop

$securePassword = ConvertTo-SecureString -String $config.certificatePassword -AsPlainText -Force
$cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2(
    $config.certificatePath, $securePassword,
    [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]::EphemeralKeySet)

$step = 'connect to Microsoft Graph'
try {
    Connect-MgGraph -TenantId $config.tenantId -ClientId $config.appId -Certificate $cert -NoWelcome -ErrorAction Stop

    $step = 'connect to Exchange Online'
    Connect-ExchangeOnline `
        -AppId $config.appId `
        -CertificateFilePath $config.certificatePath `
        -CertificatePassword $securePassword `
        -Organization $config.tenantId `
        -ShowBanner:$false `
        -ErrorAction Stop

    # ── Look up and check, changing nothing ─────────────────────────────────
    # Filters return nothing when there is no match, so a real failure (such
    # as throttling) still throws instead of looking like "not found".
    $step = 'look up the mailbox'
    $mailbox = @(Get-Mailbox -Filter "EmailAddresses -eq 'smtp:$($config.currentAddress)'" -ErrorAction Stop)
    if ($mailbox.Count -ne 1) {
        Write-Result -Status 'not_found'
        exit 0
    }
    $mailbox = $mailbox[0]
    $userId = "$($mailbox.ExternalDirectoryObjectId)"
    if ([string]::IsNullOrWhiteSpace($userId)) { throw 'The mailbox has no Entra account.' }

    $step = 'check that the new address is free'
    $holder = Get-Recipient -Filter "EmailAddresses -eq 'smtp:$newAddress'" -ErrorAction Stop |
        Where-Object { "$($_.ExternalDirectoryObjectId)" -ne $userId } | Select-Object -First 1
    if ($holder) {
        Write-Result -Status 'address_in_use' -Detail "$($holder.DisplayName) ($($holder.RecipientTypeDetails))"
        exit 0
    }
    # An account without a mailbox isn't an Exchange recipient.
    $holder = Get-MgUser -Filter "userPrincipalName eq '$newAddress'" -Property Id, DisplayName -ErrorAction Stop |
        Select-Object -First 1
    if ($holder -and $holder.Id -ne $userId) {
        Write-Result -Status 'address_in_use' -Detail "$($holder.DisplayName) (account without a mailbox)"
        exit 0
    }

    # ── Step 1: email addresses ─────────────────────────────────────────────
    $step = 'change the email address'
    # "SMTP:" (upper case) marks the primary address, "smtp:" an alias.
    $existing = @($mailbox.EmailAddresses | ForEach-Object { "$_" })
    if ($existing -cnotcontains "SMTP:$newAddress") {
        $addresses = @("SMTP:$newAddress")
        foreach ($address in $existing) {
            if ($address -notlike 'smtp:*') { $addresses += $address }
            elseif ($address -ne "smtp:$newAddress") { $addresses += "smtp:$($address.Substring(5))" }
        }
        Set-Mailbox -Identity $userId -EmailAddresses $addresses -ErrorAction Stop | Out-Null
    }

    # ── Step 2: sign-in address and names ───────────────────────────────────
    $names = @{ DisplayName = "$($config.firstName) $($config.lastName)".Trim() }
    if ($holder -and $holder.DisplayName -ceq $names.DisplayName) {
        # Already done, perhaps by hand because Entra refused to let the app
        # do it. Asking again would only be refused again.
        Write-Result -Status 'renamed'
        exit 0
    }
    # Graph rejects empty strings.
    if ($config.firstName) { $names['GivenName'] = $config.firstName }
    if ($config.lastName) { $names['Surname'] = $config.lastName }
    try {
        Update-MgUser -UserId $userId -UserPrincipalName $newAddress @names -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Result -Status 'sign_in_failed' -Detail $_.Exception.Message
        exit 0
    }
    Write-Result -Status 'renamed'
}
catch {
    # Not Write-Error: with ErrorActionPreference Stop it would throw here.
    [Console]::Error.WriteLine("Failed to $($step): $($_.Exception.Message)")
    exit 1
}
finally {
    Disconnect-ExchangeOnline -Confirm:$false -ErrorAction SilentlyContinue | Out-Null
    Disconnect-MgGraph -ErrorAction SilentlyContinue | Out-Null
}

exit 0
