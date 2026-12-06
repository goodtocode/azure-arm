Describe 'Hosted registration reconciliation' {
    BeforeEach {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force (Join-Path $root 'lib'), (Join-Path $root 'entra') | Out-Null
        Copy-Item (Join-Path $PSScriptRoot '..\New-EntraDotnetSolution.ps1') (Join-Path $root 'New-EntraDotnetSolution.ps1')
        Set-Content (Join-Path $root 'lib\Dotnet.Common.ps1') @'
function Get-DotnetProjectName { param($ProjectPath) return 'synthetic' }
function Save-DotnetUserSecrets { throw 'Hosted reconciliation must not write local settings.' }
'@
        Set-Content (Join-Path $root 'entra\New-EntraAppRegistration.ps1') @'
param($Type, $TenantId, $AppRegistrationName, $ApiAppId, $RedirectUris, $LogoutUri, $ProjectName, $ApiRole, $ApplicationRoles, $StrictApplicationRoles, [switch]$SkipPrerequisites, [switch]$GenerateSecret, [switch]$RotateSecret)
if ($GenerateSecret -or $RotateSecret) { throw 'Hosted reconciliation must not create credentials.' }
$global:HostedRegistrationNames += $AppRegistrationName
[pscustomobject]@{ Type = $Type; AppId = "$Type-id"; Created = $false; Secret = '' }
'@
        Set-Content (Join-Path $root 'entra\Grant-EntraConsent.ps1') 'param($TenantId, $ApiAppId, $WebAppId, $E2EAppId, $AutoConsent)'
        Set-Content (Join-Path $root 'entra\Set-EntraDownstreamApiPermission.ps1') @'
param($TenantId, $ClientAppId, $ResourceAppId, $Scopes, [switch]$GrantAdminConsent)
$global:DownstreamRequest = @{ TenantId = $TenantId; ClientAppId = $ClientAppId; ResourceAppId = $ResourceAppId; Scopes = $Scopes; GrantAdminConsent = $GrantAdminConsent.IsPresent }
'@
        function dotnet { }
        Mock dotnet { '10.0.100' }
        $global:HostedRegistrationNames = @()
        $global:DownstreamRequest = $null
        $script:registrationScript = Join-Path $root 'New-EntraDotnetSolution.ps1'
    }

    AfterEach { Remove-Variable -Name HostedRegistrationNames, DownstreamRequest -Scope Global }

    It 'returns hosted IDs without generating credentials or changing local configuration' {
        $result = & $script:registrationScript -EntraInstanceUrl 'https://login.microsoftonline.com/' `
            -TenantId '11111111-1111-1111-1111-111111111111' -ApiAppRegistrationName 'hosted-api' `
            -WebAppRegistrationName 'hosted-web' -WebProjectPath 'web.csproj' `
            -IncludeE2E -E2EAppRegistrationName 'hosted-e2e' -E2EProjectPath 'e2e.csproj' `
            -SkipProjectConfiguration -PassThru
        $result.ApiClientId | Should -Be 'Api-id'
        $result.WebClientId | Should -Be 'Web-id'
        $result.E2EClientId | Should -Be 'E2E-id'
        $global:HostedRegistrationNames | Should -Be @('hosted-api', 'hosted-web', 'hosted-e2e')
        Should -Invoke dotnet -Times 0 -Exactly
    }

    It 'rejects hosted secret generation before registering anything' {
        { & $script:registrationScript -EntraInstanceUrl 'https://login.microsoftonline.com/' `
            -TenantId '11111111-1111-1111-1111-111111111111' -ApiAppRegistrationName 'hosted-api' `
            -SkipProjectConfiguration -GenerateSecrets } | Should -Throw '*cannot generate client secrets*'
        $global:HostedRegistrationNames.Count | Should -Be 0
    }

    It 'configures the optional downstream permission with explicit consent' -ForEach @(
        @{ Consent = $true }
        @{ Consent = $false }
    ) {
        & $script:registrationScript -EntraInstanceUrl 'https://login.microsoftonline.com/' `
            -TenantId '11111111-1111-1111-1111-111111111111' -ApiAppRegistrationName 'hosted-api' `
            -DownstreamApiClientId '33333333-3333-3333-3333-333333333333' -DownstreamApiScopes @('access_as_user', 'assets.read') `
            -AutoConsent:$Consent -SkipProjectConfiguration | Out-Null
        $global:DownstreamRequest.TenantId | Should -Be '11111111-1111-1111-1111-111111111111'
        $global:DownstreamRequest.ClientAppId | Should -Be 'Api-id'
        $global:DownstreamRequest.ResourceAppId | Should -Be '33333333-3333-3333-3333-333333333333'
        $global:DownstreamRequest.Scopes | Should -Be @('access_as_user', 'assets.read')
        $global:DownstreamRequest.GrantAdminConsent | Should -Be $Consent
    }

    It 'propagates downstream reconciliation failures' {
        Set-Content (Join-Path $root 'entra\Set-EntraDownstreamApiPermission.ps1') 'throw "Downstream reconciliation failed."'
        { & $script:registrationScript -EntraInstanceUrl 'https://login.microsoftonline.com/' `
            -TenantId '11111111-1111-1111-1111-111111111111' -ApiAppRegistrationName 'hosted-api' `
            -WebAppRegistrationName 'hosted-web' -DownstreamApiClientId '33333333-3333-3333-3333-333333333333' `
            -SkipProjectConfiguration } | Should -Throw '*Downstream reconciliation failed*'
        $global:HostedRegistrationNames | Should -Be @('hosted-api')
    }

    It 'rejects invalid downstream inputs before registration' -ForEach @(
        @{ Arguments = @{ DownstreamApiClientId = 'bad-id' } }
        @{ Arguments = @{ DownstreamApiClientId = '33333333-3333-3333-3333-333333333333'; DownstreamApiScopes = @('bad scope') } }
        @{ Arguments = @{ DownstreamApiScopes = @('access_as_user') } }
    ) {
        { & $script:registrationScript -EntraInstanceUrl 'https://login.microsoftonline.com/' `
            -TenantId '11111111-1111-1111-1111-111111111111' -ApiAppRegistrationName 'hosted-api' `
            -SkipProjectConfiguration @Arguments } | Should -Throw
        $global:HostedRegistrationNames.Count | Should -Be 0
    }
}
