targetScope = 'resourceGroup'

@description('Existing Front Door profile name.')
@minLength(3)
@maxLength(63)
param profileName string

@description('Shared endpoint name.')
@minLength(1)
@maxLength(46)
param name string

resource profile 'Microsoft.Cdn/profiles@2023-05-01' existing = {
  name: profileName
}

resource endpoint 'Microsoft.Cdn/profiles/afdEndpoints@2023-05-01' = {
  parent: profile
  name: name
  location: 'global'
  properties: {
    enabledState: 'Enabled'
  }
}

@description('Shared endpoint resource ID.')
output id string = endpoint.id

@description('Azure-assigned endpoint hostname.')
output hostName string = endpoint.properties.hostName
