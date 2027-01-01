BeforeAll {
    $script:bicep = (Resolve-Path "$PSScriptRoot\..").Path
}

Describe 'Low-cost edge Bicep contract' {
    It 'defaults to Standard and skips fixed-cost modules when origins are empty' {
        $json = az bicep build --stdout --file "$bicep\templates\platform-shared-edge-frontdoor.bicep"
        $LASTEXITCODE | Should -Be 0
        $template = ($json -join "`n") | ConvertFrom-Json
        $template.parameters.afdSku.defaultValue | Should -Be 'Standard_AzureFrontDoor'
        $template.parameters.wafRateLimitThreshold.defaultValue | Should -Be 300
        $template.parameters.wafProbePathPolicies.defaultValue | Should -BeNullOrEmpty
        $template.parameters.origins.defaultValue | Should -BeNullOrEmpty
        $resources = if ($template.resources -is [array]) { $template.resources } else { $template.resources.PSObject.Properties.Value }
        $modules = @($resources | Where-Object { $_.type -eq 'Microsoft.Resources/deployments' -and $_.name -in @('afdName', 'wafName') })
        $modules.Count | Should -Be 2
        foreach ($module in $modules) { $module.condition | Should -Be "[variables('hasOrigins')]" }
        $template.outputs.resourceId.value | Should -Match "if\(variables\('hasOrigins'\)"
    }

    Describe 'Staged shared edge Bicep contract' {
        It 'does not publish public DNS or expose domain verification values in the edge deployment' {
            $json = az bicep build --stdout --file "$bicep\templates\platform-shared-edge-staged.bicep"
            $LASTEXITCODE | Should -Be 0
            $template = ($json -join "`n") | ConvertFrom-Json -AsHashtable
            @($template.resources.Values | Where-Object type -eq 'Microsoft.Network/dnsZones/CNAME').Count | Should -Be 0
            @($template.outputs.Keys | Where-Object { $_ -match '(?i)token|validation' }).Count | Should -Be 0
            $template.parameters.origins.defaultValue | Should -BeNullOrEmpty
            $template.parameters.phase.allowedValues | Should -Be @('prepare', 'route')
        }

        It 'publishes only CNAME resources in the separate DNS deployment' {
            $json = az bicep build --stdout --file "$bicep\templates\platform-shared-edge-publish.bicep"
            $LASTEXITCODE | Should -Be 0
            $template = ($json -join "`n") | ConvertFrom-Json -AsHashtable
            $resources = @($template.resources.Values | Where-Object { -not $_.existing })
            $resources.Count | Should -Be 1
            $resources[0].type | Should -Be 'Microsoft.Network/dnsZones/CNAME'
        }

        It 'uses HTTPS permanent redirects while preserving paths and query strings' {
            $json = az bicep build --stdout --file "$bicep\modules\afdrule-frontdoorredirect.bicep"
            $LASTEXITCODE | Should -Be 0
            $template = ($json -join "`n") | ConvertFrom-Json -AsHashtable
            $resources = if ($template.resources -is [array]) { $template.resources } else { $template.resources.Values }
            $rule = @($resources | Where-Object type -eq 'Microsoft.Cdn/profiles/ruleSets/rules')[0]
            $action = $rule.properties.actions[0]
            $action.name | Should -Be 'UrlRedirect'
            $action.parameters.redirectType | Should -Be 'Moved'
            $action.parameters.destinationProtocol | Should -Be 'Https'
            $action.parameters.ContainsKey('customPath') | Should -BeFalse
            $action.parameters.ContainsKey('customQueryString') | Should -BeFalse
        }

        It 'keeps the default endpoint disabled and origin certificate checking enabled' {
            $json = az bicep build --stdout --file "$bicep\modules\afdroute-frontdoorroute.bicep"
            $LASTEXITCODE | Should -Be 0
            $template = ($json -join "`n") | ConvertFrom-Json -AsHashtable
            $resources = if ($template.resources -is [array]) { $template.resources } else { $template.resources.Values }
            $route = @($resources | Where-Object type -eq 'Microsoft.Cdn/profiles/afdEndpoints/routes')[0]
            $route.properties.linkToDefaultDomain | Should -Be 'Disabled'
            $route.properties.forwardingProtocol | Should -Be 'HttpsOnly'
            $json = az bicep build --stdout --file "$bicep\modules\afdgroup-frontdoororigin.bicep"
            $LASTEXITCODE | Should -Be 0
            $template = ($json -join "`n") | ConvertFrom-Json -AsHashtable
            $resources = if ($template.resources -is [array]) { $template.resources } else { $template.resources.Values }
            $origin = @($resources | Where-Object type -eq 'Microsoft.Cdn/profiles/originGroups/origins')[0]
            $origin.properties.enforceCertificateNameCheck | Should -BeTrue
        }

        It 'stages redirect domains separately from WAF and route association' {
            $json = az bicep build --stdout --file "$bicep\templates\platform-shared-edge-redirects.bicep"
            $LASTEXITCODE | Should -Be 0
            $template = ($json -join "`n") | ConvertFrom-Json -AsHashtable
            $domain = @($template.resources.Values | Where-Object name -like '*afdRedirectDomain-*')[0]
            $route = @($template.resources.Values | Where-Object name -like '*afdRedirectRoute-*')[0]
            $security = @($template.resources.Values | Where-Object name -eq 'afdSecurityName')[0]
            $domain.condition | Should -Be "[equals(parameters('phase'), 'prepare')]"
            $route.condition | Should -Be "[equals(parameters('phase'), 'route')]"
            $security.condition | Should -Be "[equals(parameters('phase'), 'route')]"
        }
    }

    It 'uses custom rate limiting on Standard and keeps managed rules Premium-only' {
        $json = az bicep build --stdout --file "$bicep\modules\fdfp-frontdoorwafpolicy.bicep"
        $LASTEXITCODE | Should -Be 0
        $template = ($json -join "`n") | ConvertFrom-Json
        $template.parameters.sku.defaultValue | Should -Be 'Standard_AzureFrontDoor'
        $template.parameters.rateLimitThreshold.defaultValue | Should -Be 300
        $resources = if ($template.resources -is [array]) { $template.resources } else { $template.resources.PSObject.Properties.Value }
        $waf = $resources | Where-Object { $_.type -eq 'Microsoft.Network/frontdoorWebApplicationFirewallPolicies' }
        $waf.properties.managedRules.managedRuleSets | Should -Be "[if(equals(parameters('sku'), 'Premium_AzureFrontDoor'), createArray(variables('defaultRuleSet'), variables('botManagerRuleSet')), createArray())]"
        $template.parameters.mode.defaultValue | Should -Be 'Prevention'
        $template.variables.rateLimitRule.action | Should -Be 'Block'
        $template.variables.rateLimitRule.rateLimitDurationInMinutes | Should -Be 1
        $template.parameters.probePathPolicies.defaultValue | Should -BeNullOrEmpty
        $template.parameters.sku.allowedValues | Should -Contain 'Premium_AzureFrontDoor'
    }

    It 'supports host-scoped blocked URI prefixes and exclusions without assuming a technology stack' {
        $json = az bicep build-params --stdout --file "$bicep\tests\fixtures\waf-probe-policies.bicepparam"
        $LASTEXITCODE | Should -Be 0
        $compiled = ($json -join "`n") | ConvertFrom-Json
        $parameters = ($compiled.parametersJson | ConvertFrom-Json -AsHashtable).parameters
        $policies = $parameters.probePathPolicies.value
        $policies.Count | Should -Be 1
        $policies[0].name | Should -Be 'ProductionReconnaissance'
        $policies[0].hostNames.Count | Should -Be 12
        $policies[0].blockedUriPrefixes.Count | Should -Be 30
        $policies[0].excludedUriPrefixes.Count | Should -Be 11

        $moduleJson = az bicep build --stdout --file "$bicep\modules\fdfp-frontdoorwafpolicy.bicep"
        $LASTEXITCODE | Should -Be 0
        $module = ($moduleJson -join "`n") | ConvertFrom-Json -AsHashtable
        $module.variables.copy[0].input.name | Should -Not -Match '-'
        $module.variables.copy[0].input.name | Should -Match 'Host'
        $module.variables.copy[0].input.name | Should -Match 'Paths'
        $expressions = @($module.variables.copy[0].input.matchConditions, $module.variables.probePathRuleParts) -join ' '
        $expressions | Should -Match 'take\(skip'
        $expressions | Should -Match 'mul\(.*hostChunkIndex'
        $expressions | Should -Match 'mul\(.*blockedChunkIndex'
        $expressions | Should -Match 'mul\(.*excludedChunkIndex'
    }

    It 'compiles the low-cost edge parameter file' {
        $json = az bicep build-params --stdout --file "$bicep\variables\platform-shared-edge-frontdoor-plat.bicepparam"
        $LASTEXITCODE | Should -Be 0
        $compiled = ($json -join "`n") | ConvertFrom-Json
        $parameters = ($compiled.parametersJson | ConvertFrom-Json).parameters
        $parameters.afdSku.value | Should -Be 'Standard_AzureFrontDoor'
        $parameters.wafRateLimitThreshold.value | Should -Be 300
        $parameters.wafProbePathPolicies.value.Count | Should -Be 0
    }
}