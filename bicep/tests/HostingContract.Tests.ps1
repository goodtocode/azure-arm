BeforeAll {
    $script:bicep = (Resolve-Path "$PSScriptRoot\..").Path
}

Describe 'App Service plan naming' {
    It 'keeps the management plan name independent of the configured SKU' {
        foreach ($environment in @('dev', 'prod')) {
            $json = az bicep build-params --stdout --file "$bicep\variables\platform-shared-mgmt-$environment.bicepparam"
            $LASTEXITCODE | Should -Be 0
            $compiled = ($json -join "`n") | ConvertFrom-Json
            $parameters = ($compiled.parametersJson | ConvertFrom-Json).parameters
            $parameters.planName.value | Should -Be "mgmt-$environment-wus2-001-asp"
            $parameters.planSku.value | Should -Be 'F1'
        }
    }

    It 'uses SKU-independent plan names in workload modes' {
        foreach ($mode in @('shared', 'network', 'zerotrust', 'standalone')) {
            $json = az bicep build-params --stdout --file "$bicep\variables\workload-digitalproduct-$mode-dev.bicepparam"
            $LASTEXITCODE | Should -Be 0
            $compiled = ($json -join "`n") | ConvertFrom-Json
            $hosting = ($compiled.parametersJson | ConvertFrom-Json).parameters.hosting.value
            if ($mode -eq 'standalone') {
                $hosting.planName | Should -Be 'PRODUCT-dev-wus2-001-asp'
                $hosting.planSku | Should -Be 'F1'
            }
            else {
                $hosting.planName | Should -Be 'mgmt-dev-wus2-001-asp'
            }
        }
    }
}
