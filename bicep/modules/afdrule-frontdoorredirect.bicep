targetScope = 'resourceGroup'

@description('Existing Front Door profile name.')
@minLength(3)
@maxLength(63)
param profileName string

@description('Alphanumeric rule set name.')
@minLength(1)
@maxLength(37)
param name string

@description('Destination HTTPS hostname.')
@minLength(1)
@maxLength(253)
param destinationHost string

resource profile 'Microsoft.Cdn/profiles@2023-05-01' existing = {
  name: profileName
}

resource ruleSet 'Microsoft.Cdn/profiles/ruleSets@2023-05-01' = {
  parent: profile
  name: name
}

resource redirect 'Microsoft.Cdn/profiles/ruleSets/rules@2023-05-01' = {
  parent: ruleSet
  name: 'redirect'
  properties: {
    order: 1
    matchProcessingBehavior: 'Stop'
    conditions: []
    actions: [
      {
        name: 'UrlRedirect'
        parameters: {
          typeName: 'DeliveryRuleUrlRedirectActionParameters'
          redirectType: 'Moved'
          destinationProtocol: 'Https'
          customHostname: destinationHost
        }
      }
    ]
  }
}

@description('Redirect rule set resource ID.')
output id string = ruleSet.id
