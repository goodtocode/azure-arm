Describe 'Hosted identity federation' {
    BeforeEach {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force $root | Out-Null
        Copy-Item (Join-Path $PSScriptRoot '..\entra\Set-HostedManagedIdentityFederation.ps1') $root
        Set-Content (Join-Path $root 'Set-EntraManagedIdentityFederation.ps1') @'
param($TenantId, $ApplicationClientId, $ManagedIdentityPrincipalId, $Name)
$global:HostedFederations += @{ App = "$ApplicationClientId"; Principal = "$ManagedIdentityPrincipalId"; Name = $Name }
'@
        $global:HostedFederations = @()
        $global:HostedWrongAccount = $false
        $global:HostedWrongApi = $false
        function az { }
        Mock az {
            $global:LASTEXITCODE = 0
            if ($args[0] -eq 'account') {
                $tenant = if ($global:HostedWrongAccount) { '99999999-9999-9999-9999-999999999999' } else { '11111111-1111-1111-1111-111111111111' }
                return (@{ tenantId = $tenant; id = '22222222-2222-2222-2222-222222222222' } | ConvertTo-Json)
            }
            $isApi = $args -contains 'api'
            $principal = if ($isApi) { '55555555-5555-5555-5555-555555555555' } else { '33333333-3333-3333-3333-333333333333' }
            $client = if ($isApi -and $global:HostedWrongApi) { '99999999-9999-9999-9999-999999999999' } elseif ($isApi) { '66666666-6666-6666-6666-666666666666' } else { '44444444-4444-4444-4444-444444444444' }
            return (@{ userAssignedIdentities = @{ identity = @{ principalId = $principal; clientId = $client } } } | ConvertTo-Json -Depth 4)
        }
        $script:path = Join-Path $root 'Set-HostedManagedIdentityFederation.ps1'
        $script:arguments = @{
            TenantId = '11111111-1111-1111-1111-111111111111'; SubscriptionId = '22222222-2222-2222-2222-222222222222'
            ResourceGroupName = 'rg'; WebAppName = 'web'; WebApplicationClientId = '77777777-7777-7777-7777-777777777777'
            WebIdentityPrincipalId = '33333333-3333-3333-3333-333333333333'; WebIdentityClientId = '44444444-4444-4444-4444-444444444444'
            ApiAppName = 'api'; ApiApplicationClientId = '88888888-8888-8888-8888-888888888888'
            ApiIdentityPrincipalId = '55555555-5555-5555-5555-555555555555'; ApiIdentityClientId = '66666666-6666-6666-6666-666666666666'
        }
    }

    AfterEach { Remove-Variable -Scope Global -Name HostedFederations, HostedWrongAccount, HostedWrongApi }

    It 'federates both registrations after checking attached identities' {
        & $script:path @script:arguments
        $global:HostedFederations.Count | Should -Be 2
        $global:HostedFederations[0].Name | Should -Be 'hosted-web'
        $global:HostedFederations[0].Principal | Should -Be $script:arguments.WebIdentityPrincipalId
        $global:HostedFederations[1].Name | Should -Be 'hosted-api'
        $global:HostedFederations[1].Principal | Should -Be $script:arguments.ApiIdentityPrincipalId
    }

    It 'federates only the web registration when API federation is omitted' {
        $inputs = $script:arguments.Clone()
        foreach ($name in @('ApiAppName', 'ApiApplicationClientId', 'ApiIdentityPrincipalId', 'ApiIdentityClientId')) { $inputs.Remove($name) }
        & $script:path @inputs
        $global:HostedFederations.Count | Should -Be 1
        $global:HostedFederations[0].Name | Should -Be 'hosted-web'
    }

    It 'rejects incomplete or empty API federation settings' -ForEach @(
        @{ Missing = 'ApiAppName' }, @{ Missing = 'ApiApplicationClientId' },
        @{ Missing = 'ApiIdentityPrincipalId' }, @{ Missing = 'ApiIdentityClientId' },
        @{ Missing = 'EmptyApiApplicationClientId' }
    ) {
        $inputs = $script:arguments.Clone()
        if ($Missing -eq 'EmptyApiApplicationClientId') { $inputs.ApiApplicationClientId = [guid]::Empty }
        else { $inputs.Remove($Missing) }
        { & $script:path @inputs } | Should -Throw '*API federation requires*'
        $global:HostedFederations.Count | Should -Be 0
        Should -Invoke az -Times 0 -Exactly
    }

    It 'checks all attachments before creating either trust' {
        $global:HostedWrongApi = $true
        { & $script:path @script:arguments } | Should -Throw '*expected user-assigned managed identity*'
        $global:HostedFederations.Count | Should -Be 0
    }

    It 'rejects a different Azure tenant before creating trust' {
        $global:HostedWrongAccount = $true
        { & $script:path @script:arguments } | Should -Throw '*workload tenant and subscription*'
        $global:HostedFederations.Count | Should -Be 0
    }
}
