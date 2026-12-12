targetScope = 'resourceGroup'

@description('Public DNS zone name.')
@minLength(1)
@maxLength(253)
param name string

@description('Tags applied to the zone.')
param tags object = {}

resource zone 'Microsoft.Network/dnsZones@2018-05-01' = {
  name: name
  location: 'global'
  tags: tags
  properties: {
    zoneType: 'Public'
  }
}

@description('DNS zone resource ID.')
output id string = zone.id

@description('Azure DNS nameservers.')
output nameServers array = zone.properties.nameServers
