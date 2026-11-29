<#
.SYNOPSIS
Reconciles an application registration's trust in a user-assigned managed identity.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][guid]$TenantId,
    [Parameter(Mandatory)][guid]$ApplicationClientId,
    [Parameter(Mandatory)][guid]$ManagedIdentityPrincipalId,
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9_-]{2,119}$')][string]$Name,
    [switch]$SkipPrerequisites
)

$ErrorActionPreference = 'Stop'
if ($TenantId -eq [guid]::Empty -or $ApplicationClientId -eq [guid]::Empty -or $ManagedIdentityPrincipalId -eq [guid]::Empty) {
    throw 'Tenant, application client, and managed identity principal IDs must be nonempty GUIDs.'
}
. "$PSScriptRoot\..\lib\Entra.Common.ps1"
if (-not $SkipPrerequisites) {
    Install-EntraPrerequisites -Modules @('Az.Accounts', 'Microsoft.Graph.Applications')
}
Connect-EntraSession -TenantId $TenantId.ToString() -GraphScopes @('Application.ReadWrite.All')

$apps = @(Get-MgApplication -Filter "appId eq '$ApplicationClientId'" -All -ErrorAction Stop)
if ($apps.Count -ne 1) { throw 'Exactly one application registration must exist in the workload tenant.' }
$identity = Get-MgServicePrincipal -ServicePrincipalId $ManagedIdentityPrincipalId -ErrorAction Stop
if (-not $identity -or $identity.ServicePrincipalType -ne 'ManagedIdentity') {
    throw 'The specified principal must be a managed identity in the workload tenant.'
}
$issuer = "https://login.microsoftonline.com/$TenantId/v2.0"
$subject = $ManagedIdentityPrincipalId.ToString()
$audience = 'api://AzureADTokenExchange'
$credentials = @(Get-MgApplicationFederatedIdentityCredential -ApplicationId $apps[0].Id -All -ErrorAction Stop)
$named = @($credentials | Where-Object { $_.Name -eq $Name })
if ($named.Count -gt 1) { throw "Multiple federated credentials named '$Name' exist." }
if ($named.Count -eq 1) {
    $current = $named[0]
    if ($current.Issuer -cne $issuer -or $current.Subject -cne $subject -or @($current.Audiences).Count -ne 1 -or $current.Audiences[0] -cne $audience) {
        throw "Federated credential '$Name' exists with different trust settings. Resolve it explicitly; setup will not replace it."
    }
    Write-Host "Federated credential '$Name' is already configured."
    return
}
if (@($credentials | Where-Object { $_.Issuer -ceq $issuer -and $_.Subject -ceq $subject }).Count -gt 0) {
    throw 'A federated credential with the same issuer and subject exists under another name. Resolve it explicitly.'
}
if ($PSCmdlet.ShouldProcess($ApplicationClientId, "Add managed identity federation '$Name'")) {
    New-MgApplicationFederatedIdentityCredential -ApplicationId $apps[0].Id -BodyParameter @{
        name = $Name
        issuer = $issuer
        subject = $subject
        audiences = @($audience)
    } -ErrorAction Stop | Out-Null
    Write-Host "Federated credential '$Name' created."
}
