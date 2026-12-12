targetScope = 'resourceGroup'

@description('Public DNS zones to prepare in this resource group.')
param zoneNames string[] = []

@description('Tags applied to the DNS zones.')
param tags object = {}

module zones '../modules/dns-publiczone.bicep' = [for zoneName in zoneNames: {
  name: 'dns-${uniqueString(zoneName)}'
  params: {
    name: zoneName
    tags: tags
  }
}]

@description('Zone resource IDs in input order.')
output zoneIds array = [for (zoneName, i) in zoneNames: zones[i].outputs.id]

@description('Azure DNS nameservers in input order.')
output nameServers array = [for (zoneName, i) in zoneNames: {
  zoneName: zoneName
  nameServers: zones[i].outputs.nameServers
}]
