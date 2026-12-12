targetScope = 'resourceGroup'

@description('Existing Front Door profile name.')
@minLength(3)
@maxLength(63)
param profileName string

@description('Existing endpoint name.')
@minLength(1)
@maxLength(46)
param endpointName string

@description('Existing WAF policy resource ID.')
@minLength(1)
param wafPolicyId string

@description('Prepare redirect domains or associate their WAF and routes.')
@allowed(['prepare', 'route'])
param phase string = 'prepare'

@description('Existing workload hostnames already protected by the shared WAF.')
param origins hostType[]

@description('Redirect hostnames and destinations.')
param redirects redirectType[]

type hostType = {
  @minLength(1)
  @maxLength(200)
  label: string
  @minLength(1)
  @maxLength(253)
  zoneName: string
}

type redirectType = {
  @minLength(1)
  @maxLength(37)
  name: string
  @minLength(1)
  @maxLength(200)
  label: string
  @minLength(1)
  @maxLength(253)
  zoneName: string
  @minLength(1)
  @maxLength(46)
  originName: string
  @minLength(1)
  @maxLength(253)
  destinationHost: string
}

var customDomainNames = map(concat(origins, redirects), item => replace('${item.label}-${item.zoneName}', '.', '-'))
var customDomainIds = map(customDomainNames, name => resourceId('Microsoft.Cdn/profiles/customDomains', profileName, name))

module domain '../modules/afddomain-frontdoordomain.bicep' = [for item in redirects: if (phase == 'prepare') {
  name: 'afdRedirectDomain-${item.name}'
  params: {
    profileName: profileName
    zoneName: item.zoneName
    label: item.label
  }
}]

module rule '../modules/afdrule-frontdoorredirect.bicep' = [for item in redirects: if (phase == 'route') {
  name: 'afdRedirectRule-${item.name}'
  params: {
    profileName: profileName
    name: item.name
    destinationHost: item.destinationHost
  }
}]

module security '../modules/afdsec-frontdoorsecuritypolicy.bicep' = if (phase == 'route') {
  name: 'afdSecurityName'
  params: {
    profileName: profileName
    name: '${profileName}-waf'
    wafPolicyId: wafPolicyId
    domainIds: []
    customDomainIds: customDomainIds
  }
}

module route '../modules/afdroute-frontdoorroute.bicep' = [for (item, i) in redirects: if (phase == 'route') {
  name: 'afdRedirectRoute-${item.name}'
  dependsOn: [
    security
    rule
  ]
  params: {
    profileName: profileName
    endpointName: endpointName
    name: 'redirect-${item.name}'
    originGroupId: resourceId('Microsoft.Cdn/profiles/originGroups', profileName, item.originName)
    customDomainId: resourceId('Microsoft.Cdn/profiles/customDomains', profileName, replace('${item.label}-${item.zoneName}', '.', '-'))
    ruleSetIds: [
      rule[i]!.outputs.id
    ]
  }
}]
