targetScope = 'resourceGroup'

@description('Existing Front Door profile name.')
@minLength(3)
@maxLength(63)
param profileName string

@description('Existing shared endpoint name.')
@minLength(1)
@maxLength(46)
param endpointName string

@description('Route name.')
@minLength(1)
@maxLength(46)
param name string

@description('Origin group resource ID.')
@minLength(1)
param originGroupId string

@description('Approved custom domain resource ID.')
@minLength(1)
param customDomainId string

@description('Rule set resource IDs to apply to the route.')
param ruleSetIds string[] = []

resource endpoint 'Microsoft.Cdn/profiles/afdEndpoints@2023-05-01' existing = {
  name: '${profileName}/${endpointName}'
}

resource route 'Microsoft.Cdn/profiles/afdEndpoints/routes@2023-05-01' = {
  parent: endpoint
  name: name
  properties: {
    originGroup: {
      id: originGroupId
    }
    customDomains: [
      {
        id: customDomainId
      }
    ]
    ruleSets: [for id in ruleSetIds: {
      id: id
    }]
    supportedProtocols: [
      'Http'
      'Https'
    ]
    patternsToMatch: [
      '/*'
    ]
    forwardingProtocol: 'HttpsOnly'
    linkToDefaultDomain: 'Disabled'
    httpsRedirect: 'Enabled'
    enabledState: 'Enabled'
  }
}

@description('Route resource ID.')
output id string = route.id
