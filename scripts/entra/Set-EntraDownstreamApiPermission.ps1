<#
.SYNOPSIS
Reconciles delegated permissions from one API registration to another in the same Entra tenant.
.EXAMPLE
pwsh -File .\.azure\scripts\entra\Set-EntraDownstreamApiPermission.ps1 -TenantId "<tenant-id>" -ClientAppId "<compass-api-client-id>" -ResourceAppId "<crucible-api-client-id>" -Scopes access_as_user
.EXAMPLE
pwsh -File .\.azure\scripts\entra\Set-EntraDownstreamApiPermission.ps1 -TenantId "<tenant-id>" -ClientAppId "<compass-api-client-id>" -ResourceAppId "<crucible-api-client-id>" -Scopes access_as_user -GrantAdminConsent
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][guid]$TenantId,
    [Parameter(Mandatory)][guid]$ClientAppId,
    [Parameter(Mandatory)][guid]$ResourceAppId,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string[]]$Scopes,
    [switch]$GrantAdminConsent,
    [switch]$SkipPrerequisites
)

$ErrorActionPreference = 'Stop'
if ($TenantId -eq [guid]::Empty -or $ClientAppId -eq [guid]::Empty -or $ResourceAppId -eq [guid]::Empty -or $ClientAppId -eq $ResourceAppId) {
    throw 'Tenant and distinct client and resource application IDs must be nonempty GUIDs.'
}
if (@($Scopes | Where-Object { [string]::IsNullOrWhiteSpace($_) -or $_ -match '\s' }).Count -gt 0) {
    throw 'Each delegated scope must be a nonempty scope name without whitespace.'
}
. "$PSScriptRoot\..\lib\Entra.Common.ps1"
if (-not $SkipPrerequisites) {
    Install-EntraPrerequisites -Modules @('Az.Accounts', 'Microsoft.Graph.Applications', 'Microsoft.Graph.Identity.SignIns')
}
$graphScopes = @('Application.ReadWrite.All', 'DelegatedPermissionGrant.Read.All')
if ($GrantAdminConsent) { $graphScopes += 'DelegatedPermissionGrant.ReadWrite.All' }
Connect-EntraSession -TenantId $TenantId.ToString() -GraphScopes $graphScopes

$client = @(Get-MgApplication -Filter "appId eq '$ClientAppId'" -All -ErrorAction Stop)
$resource = @(Get-MgApplication -Filter "appId eq '$ResourceAppId'" -All -ErrorAction Stop)
if ($client.Count -ne 1 -or $resource.Count -ne 1) {
    throw 'Both API registrations must exist uniquely in the selected identity tenant.'
}
if ("api://$ResourceAppId" -notin @($resource[0].IdentifierUris)) {
    throw 'The downstream API must expose its default api://<client-id> identifier URI.'
}
$wanted = foreach ($scope in ($Scopes | Select-Object -Unique)) {
    $matches = @($resource[0].Api.Oauth2PermissionScopes | Where-Object { $_.Value -eq $scope -and $_.IsEnabled })
    if ($matches.Count -ne 1) { throw "Exactly one enabled delegated scope '$scope' must exist on the downstream API." }
    @{ Id = $matches[0].Id; Type = 'Scope' }
}
$merged = Get-MergedResourceAccess $client[0] $ResourceAppId.ToString() @($wanted)
if ($merged -and $PSCmdlet.ShouldProcess($ClientAppId, 'Add downstream API permissions')) {
    Update-MgApplication -ApplicationId $client[0].Id -RequiredResourceAccess $merged -ErrorAction Stop
}
if ($WhatIfPreference) { return }

$clientSp = @(Get-MgServicePrincipal -Filter "appId eq '$ClientAppId'" -All -ErrorAction Stop)
$resourceSp = @(Get-MgServicePrincipal -Filter "appId eq '$ResourceAppId'" -All -ErrorAction Stop)
if ($clientSp.Count -ne 1 -or $resourceSp.Count -ne 1) {
    throw 'Both API service principals must exist uniquely in the selected identity tenant.'
}
$grants = @(Get-MgOauth2PermissionGrant -Filter "clientId eq '$($clientSp[0].Id)' and resourceId eq '$($resourceSp[0].Id)' and consentType eq 'AllPrincipals'" -All -ErrorAction Stop)
if ($grants.Count -gt 1) { throw 'Multiple tenant-wide delegated grants exist for these APIs; resolve them before continuing.' }
$existingScopes = if ($grants.Count -eq 1) { @($grants[0].Scope -split ' ' | Where-Object { $_ }) } else { @() }
$combined = @(@($existingScopes) + @($Scopes) | Select-Object -Unique)
$missing = @($Scopes | Where-Object { $_ -notin $existingScopes })
if ($missing.Count -gt 0 -and $GrantAdminConsent -and $PSCmdlet.ShouldProcess($ClientAppId, 'Grant tenant-wide delegated consent')) {
    if ($grants.Count -eq 1) {
        Update-MgOauth2PermissionGrant -OAuth2PermissionGrantId $grants[0].Id -Scope ($combined -join ' ') -ErrorAction Stop | Out-Null
    }
    else {
        New-MgOauth2PermissionGrant -ClientId $clientSp[0].Id -ConsentType AllPrincipals -ResourceId $resourceSp[0].Id -Scope ($combined -join ' ') -ErrorAction Stop | Out-Null
    }
    $confirmed = $false
    for ($attempt = 0; $attempt -lt 5 -and -not $confirmed; $attempt++) {
        $verified = @(Get-MgOauth2PermissionGrant -Filter "clientId eq '$($clientSp[0].Id)' and resourceId eq '$($resourceSp[0].Id)' and consentType eq 'AllPrincipals'" -All -ErrorAction Stop)
        if ($verified.Count -gt 1) { throw 'Multiple tenant-wide delegated grants exist for these APIs; resolve them before continuing.' }
        if ($verified.Count -eq 1) {
            $verifiedScopes = @($verified[0].Scope -split ' ' | Where-Object { $_ })
            $confirmed = @($combined | Where-Object { $_ -notin $verifiedScopes }).Count -eq 0
        }
        if (-not $confirmed -and $attempt -lt 4) { Start-Sleep -Seconds 1 }
    }
    if (-not $confirmed) { throw 'Delegated consent was submitted but could not be verified; rerun setup after checking the grant.' }
    Write-Host 'Delegated permission and tenant-wide consent reconciled and verified.'
}
elseif ($missing.Count -gt 0) {
    Write-Warning 'Delegated permission is configured, but tenant-wide consent is not confirmed. An authorized administrator must grant consent.'
}
else {
    Write-Host 'Delegated permission and tenant-wide consent are already present.'
}
