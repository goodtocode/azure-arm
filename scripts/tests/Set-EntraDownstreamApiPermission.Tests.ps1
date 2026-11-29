BeforeAll {
    Import-Module Az.Accounts
    Import-Module Microsoft.Graph.Applications
    Import-Module Microsoft.Graph.Identity.SignIns
    $script:path = Join-Path $PSScriptRoot '..\entra\Set-EntraDownstreamApiPermission.ps1'
    $script:tenant = '11111111-1111-1111-1111-111111111111'
    $script:clientId = '22222222-2222-2222-2222-222222222222'
    $script:resourceId = '33333333-3333-3333-3333-333333333333'
}

Describe 'Downstream delegated permission reconciliation' {
    BeforeEach {
        Mock Connect-AzAccount { throw 'Unexpected live Azure authentication.' }
        Mock Connect-MgGraph { throw 'Unexpected live Graph authentication.' }
        Mock Get-AzContext { [pscustomobject]@{ Tenant = [pscustomobject]@{ Id = '11111111-1111-1111-1111-111111111111' } } }
        Mock Get-MgContext { [pscustomobject]@{ TenantId = '11111111-1111-1111-1111-111111111111'; Scopes = @('Application.ReadWrite.All', 'DelegatedPermissionGrant.Read.All', 'DelegatedPermissionGrant.ReadWrite.All') } }
        Mock Get-MgApplication {
            if ($Filter -like '*22222222-2222-2222-2222-222222222222*') {
                [pscustomobject]@{ Id = 'client-object'; RequiredResourceAccess = @(
                    [pscustomobject]@{ ResourceAppId = 'existing-resource'; ResourceAccess = @([pscustomobject]@{ Id = 'existing-id'; Type = 'Scope' }) }
                ) }
            }
            else {
                [pscustomobject]@{ IdentifierUris = @('api://33333333-3333-3333-3333-333333333333'); Api = [pscustomobject]@{ Oauth2PermissionScopes = @(
                    [pscustomobject]@{ Value = 'access_as_user'; IsEnabled = $true; Id = 'scope-id' }
                ) } }
            }
        }
        Mock Get-MgServicePrincipal {
            if ($Filter -like '*22222222-2222-2222-2222-222222222222*') { [pscustomobject]@{ Id = 'client-sp' } }
            else { [pscustomobject]@{ Id = 'resource-sp' } }
        }
        $global:DownstreamTestGrant = 'existing.scope'
        Mock Get-MgOauth2PermissionGrant { [pscustomobject]@{ Id = 'grant'; Scope = $global:DownstreamTestGrant } }
        Mock Update-MgApplication {}
        Mock Update-MgOauth2PermissionGrant { $global:DownstreamTestGrant = $Scope }
        Mock New-MgOauth2PermissionGrant {}
    }

    AfterEach { Remove-Variable -Name DownstreamTestGrant -Scope Global -ErrorAction SilentlyContinue }

    It 'adds the scope and preserves existing permissions and consent' {
        & $script:path -TenantId $script:tenant -ClientAppId $script:clientId -ResourceAppId $script:resourceId -Scopes 'access_as_user' -GrantAdminConsent -SkipPrerequisites -Confirm:$false
        Should -Invoke Update-MgApplication -Times 1 -Exactly -ParameterFilter {
            @($RequiredResourceAccess | Where-Object { $_.ResourceAppId -eq 'existing-resource' }).Count -eq 1 -and
            @($RequiredResourceAccess | Where-Object { $_.ResourceAppId -eq $script:resourceId }).Count -eq 1
        }
        Should -Invoke Update-MgOauth2PermissionGrant -Times 1 -Exactly -ParameterFilter { $Scope -eq 'existing.scope access_as_user' }
    }

    It 'does not grant consent without explicit authorization' {
        & $script:path -TenantId $script:tenant -ClientAppId $script:clientId -ResourceAppId $script:resourceId -Scopes 'access_as_user' -SkipPrerequisites -Confirm:$false -WarningAction SilentlyContinue
        Should -Invoke Update-MgOauth2PermissionGrant -Times 0 -Exactly
        Should -Invoke New-MgOauth2PermissionGrant -Times 0 -Exactly
    }

    It 'does not rewrite an existing permission or consent' {
        Mock Get-MgApplication {
            if ($Filter -like '*22222222-2222-2222-2222-222222222222*') {
                [pscustomobject]@{ Id = 'client-object'; RequiredResourceAccess = @(
                    [pscustomobject]@{ ResourceAppId = '33333333-3333-3333-3333-333333333333'; ResourceAccess = @([pscustomobject]@{ Id = 'scope-id'; Type = 'Scope' }) }
                ) }
            }
            else {
                [pscustomobject]@{ IdentifierUris = @('api://33333333-3333-3333-3333-333333333333'); Api = [pscustomobject]@{ Oauth2PermissionScopes = @(
                    [pscustomobject]@{ Value = 'access_as_user'; IsEnabled = $true; Id = 'scope-id' }
                ) } }
            }
        }
        Mock Get-MgOauth2PermissionGrant { [pscustomobject]@{ Id = 'grant'; Scope = 'existing.scope access_as_user' } }
        & $script:path -TenantId $script:tenant -ClientAppId $script:clientId -ResourceAppId $script:resourceId -Scopes 'access_as_user' -GrantAdminConsent -SkipPrerequisites -Confirm:$false
        Should -Invoke Update-MgApplication -Times 0 -Exactly
        Should -Invoke Update-MgOauth2PermissionGrant -Times 0 -Exactly
    }

    It 'fails before changing permissions when a scope is unavailable' {
        { & $script:path -TenantId $script:tenant -ClientAppId $script:clientId -ResourceAppId $script:resourceId -Scopes 'missing' -SkipPrerequisites -Confirm:$false } | Should -Throw '*enabled delegated scope*'
        Should -Invoke Update-MgApplication -Times 0 -Exactly
    }
}
