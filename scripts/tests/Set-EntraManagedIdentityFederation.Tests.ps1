BeforeAll {
    Import-Module Az.Accounts
    Import-Module Microsoft.Graph.Applications
    $script:path = Join-Path $PSScriptRoot '..\entra\Set-EntraManagedIdentityFederation.ps1'
    $script:tenant = '11111111-1111-1111-1111-111111111111'
    $script:client = '22222222-2222-2222-2222-222222222222'
    $script:principal = '33333333-3333-3333-3333-333333333333'
}

Describe 'Managed identity federation reconciliation' {
    BeforeEach {
        Mock Connect-AzAccount { throw 'Unexpected live Azure authentication.' }
        Mock Connect-MgGraph { throw 'Unexpected live Graph authentication.' }
        Mock Get-AzContext { [pscustomobject]@{ Tenant = [pscustomobject]@{ Id = '11111111-1111-1111-1111-111111111111' } } }
        Mock Get-MgContext { [pscustomobject]@{ TenantId = '11111111-1111-1111-1111-111111111111'; Scopes = @('Application.ReadWrite.All') } }
        Mock Get-MgApplication { [pscustomobject]@{ Id = 'application-object' } }
        Mock Get-MgServicePrincipal { [pscustomobject]@{ ServicePrincipalType = 'ManagedIdentity' } }
        Mock Get-MgApplicationFederatedIdentityCredential { @() }
        Mock New-MgApplicationFederatedIdentityCredential {}
        $script:arguments = @{ TenantId = $script:tenant; ApplicationClientId = $script:client; ManagedIdentityPrincipalId = $script:principal; Name = 'host-identity'; SkipPrerequisites = $true; Confirm = $false }
    }

    It 'creates the exact managed identity trust' {
        & $script:path @script:arguments
        Should -Invoke New-MgApplicationFederatedIdentityCredential -Times 1 -Exactly -ParameterFilter {
            $ApplicationId -eq 'application-object' -and
            $BodyParameter.issuer -eq 'https://login.microsoftonline.com/11111111-1111-1111-1111-111111111111/v2.0' -and
            $BodyParameter.subject -eq '33333333-3333-3333-3333-333333333333' -and
            $BodyParameter.audiences[0] -eq 'api://AzureADTokenExchange'
        }
    }

    It 'reuses matching trust without mutation' {
        Mock Get-MgApplicationFederatedIdentityCredential {
            [pscustomobject]@{ Name = 'host-identity'; Issuer = 'https://login.microsoftonline.com/11111111-1111-1111-1111-111111111111/v2.0'; Subject = '33333333-3333-3333-3333-333333333333'; Audiences = @('api://AzureADTokenExchange') }
        }
        & $script:path @script:arguments
        Should -Invoke New-MgApplicationFederatedIdentityCredential -Times 0 -Exactly
    }

    It 'rejects a conflicting trust instead of replacing it' {
        Mock Get-MgApplicationFederatedIdentityCredential {
            [pscustomobject]@{ Name = 'host-identity'; Issuer = 'https://invalid.example'; Subject = 'other'; Audiences = @('api://AzureADTokenExchange') }
        }
        { & $script:path @script:arguments } | Should -Throw '*different trust settings*'
        Should -Invoke New-MgApplicationFederatedIdentityCredential -Times 0 -Exactly
    }

    It 'does not mutate when WhatIf is specified' {
        & $script:path @script:arguments -WhatIf
        Should -Invoke New-MgApplicationFederatedIdentityCredential -Times 0 -Exactly
    }
}
