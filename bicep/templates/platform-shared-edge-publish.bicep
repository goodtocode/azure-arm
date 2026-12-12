targetScope = 'resourceGroup'

@description('Existing Front Door profile name.')
@minLength(3)
@maxLength(63)
param profileName string

@description('Existing endpoint name.')
@minLength(1)
@maxLength(46)
param endpointName string

@description('Non-apex DNS records to direct to the endpoint.')
param records recordType[]

type recordType = {
  @minLength(1)
  @maxLength(253)
  zoneName: string
  @minLength(1)
  @maxLength(200)
  label: string
}

resource endpoint 'Microsoft.Cdn/profiles/afdEndpoints@2023-05-01' existing = {
  name: '${profileName}/${endpointName}'
}

resource zones 'Microsoft.Network/dnsZones@2018-05-01' existing = [for item in records: {
  name: item.zoneName
}]

resource cname 'Microsoft.Network/dnsZones/CNAME@2018-05-01' = [for (item, i) in records: {
  parent: zones[i]
  name: item.label
  properties: {
    TTL: 300
    CNAMERecord: {
      cname: endpoint.properties.hostName
    }
  }
}]
