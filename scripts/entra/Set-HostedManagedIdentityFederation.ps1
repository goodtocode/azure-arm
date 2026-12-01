<#
.SYNOPSIS
Verifies workload identity attachment and reconciles hosted application trust.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][guid]$TenantId,
    [Parameter(Mandatory)][guid]$SubscriptionId,
    [Parameter(Mandatory)][string]$ResourceGroupName,
    [Parameter(Mandatory)][string]$WebAppName,
    [Parameter(Mandatory)][guid]$WebApplicationClientId,
    [Parameter(Mandatory)][guid]$WebIdentityPrincipalId,
    [Parameter(Mandatory)][guid]$WebIdentityClientId,
    [string]$ApiAppName,
    [guid]$ApiApplicationClientId,
    [guid]$ApiIdentityPrincipalId,
    [guid]$ApiIdentityClientId
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
foreach ($id in @($TenantId, $SubscriptionId, $WebApplicationClientId, $WebIdentityPrincipalId, $WebIdentityClientId)) {
    if ($id -eq [guid]::Empty) { throw 'Tenant, subscription, application, and Web managed identity IDs must be nonempty GUIDs.' }
}
$apiParameters = @('ApiAppName', 'ApiApplicationClientId', 'ApiIdentityPrincipalId', 'ApiIdentityClientId')
$hasApi = @($apiParameters | Where-Object { $PSBoundParameters.ContainsKey($_) }).Count -gt 0
if ($hasApi -and ([string]::IsNullOrWhiteSpace($ApiAppName) -or
    -not $ApiApplicationClientId -or $ApiApplicationClientId -eq [guid]::Empty -or
    -not $ApiIdentityPrincipalId -or $ApiIdentityPrincipalId -eq [guid]::Empty -or
    -not $ApiIdentityClientId -or $ApiIdentityClientId -eq [guid]::Empty)) {
    throw 'API federation requires an app name and nonempty managed identity IDs.'
}

$accountJson = az account show --output json
if ($LASTEXITCODE -ne 0) { throw 'Unable to inspect the Azure CLI account.' }
$account = $accountJson | ConvertFrom-Json
if ([string]$account.tenantId -ne $TenantId.ToString() -or [string]$account.id -ne $SubscriptionId.ToString()) {
    throw 'The Azure CLI account must select the workload tenant and subscription.'
}

function Assert-IdentityAttached([string]$AppName, [guid]$PrincipalId, [guid]$ClientId) {
    $json = az webapp identity show --resource-group $ResourceGroupName --name $AppName --output json
    if ($LASTEXITCODE -ne 0) { throw "Unable to inspect the managed identities on app '$AppName'." }
    $identity = $json | ConvertFrom-Json
    $property = $identity.PSObject.Properties['userAssignedIdentities']
    if (-not $property -or -not $property.Value) { throw "App '$AppName' has no user-assigned managed identity." }
    $matches = @($property.Value.PSObject.Properties | Where-Object {
        [string]$_.Value.principalId -eq $PrincipalId.ToString() -and [string]$_.Value.clientId -eq $ClientId.ToString()
    })
    if ($matches.Count -ne 1) { throw "App '$AppName' does not have the expected user-assigned managed identity." }
}

Assert-IdentityAttached $WebAppName $WebIdentityPrincipalId $WebIdentityClientId
if ($hasApi) { Assert-IdentityAttached $ApiAppName $ApiIdentityPrincipalId $ApiIdentityClientId }
& "$PSScriptRoot\Set-EntraManagedIdentityFederation.ps1" -TenantId $TenantId -ApplicationClientId $WebApplicationClientId `
    -ManagedIdentityPrincipalId $WebIdentityPrincipalId -Name 'hosted-web'
if ($hasApi) {
    & "$PSScriptRoot\Set-EntraManagedIdentityFederation.ps1" -TenantId $TenantId -ApplicationClientId $ApiApplicationClientId `
        -ManagedIdentityPrincipalId $ApiIdentityPrincipalId -Name 'hosted-api'
}
