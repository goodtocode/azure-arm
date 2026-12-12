targetScope = 'resourceGroup'

@description('Existing Front Door profile name.')
@minLength(3)
@maxLength(63)
param profileName string

@description('Existing Azure DNS zone in this resource group.')
@minLength(1)
@maxLength(253)
param zoneName string

@description('Non-apex DNS label.')
@minLength(1)
@maxLength(200)
param label string

resource profile 'Microsoft.Cdn/profiles@2023-05-01' existing = {
  name: profileName
}

resource zone 'Microsoft.Network/dnsZones@2018-05-01' existing = {
  name: zoneName
}

resource domain 'Microsoft.Cdn/profiles/customDomains@2026-07-01' = {
  parent: profile
  name: replace('${label}-${zoneName}', '.', '-')
  properties: {
    hostName: '${label}.${zoneName}'
    azureDnsZone: {
      id: zone.id
    }
    tlsSettings: {
      certificateType: 'ManagedCertificate'
      cipherSuiteSetType: 'Customized'
      minimumTlsVersion: 'TLS13'
      customizedCipherSuiteSet: {
        cipherSuiteSetForTls13: [
          'TLS_AES_128_GCM_SHA256'
          'TLS_AES_256_GCM_SHA384'
        ]
      }
      serverTlsGroupPolicy: 'Standard'
    }
  }
}

resource validation 'Microsoft.Network/dnsZones/TXT@2018-05-01' = {
  parent: zone
  name: '_dnsauth.${label}'
  properties: {
    TTL: 300
    TXTRecords: [
      {
        value: [
          domain.properties.validationProperties.validationToken
        ]
      }
    ]
  }
}

@description('Custom domain resource ID.')
output id string = domain.id

@description('Custom domain resource name.')
output name string = domain.name
