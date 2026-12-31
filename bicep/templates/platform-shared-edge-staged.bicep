targetScope = 'resourceGroup'

@description('Tags applied to the profile and WAF.')
param tags object = {}

@description('Front Door profile name.')
@minLength(3)
@maxLength(63)
param afdName string

@description('Shared endpoint name.')
@minLength(1)
@maxLength(46)
param endpointName string

@description('Front Door tier.')
@allowed(['Standard_AzureFrontDoor', 'Premium_AzureFrontDoor'])
param afdSku string = 'Standard_AzureFrontDoor'

@description('WAF mode.')
@allowed(['Prevention', 'Detection'])
param wafMode string = 'Prevention'

@description('Requests per client IP per minute; 0 disables the rate limit.')
@minValue(0)
@maxValue(100000)
param wafRateLimitThreshold int = 300

@description('Host-scoped Front Door reconnaissance path policies. Environment parameter files own the include/exclude lists.')
param wafProbePathPolicies probePathPolicyType[] = []

@description('Prepare domains and validation records, then route approved domains.')
@allowed(['prepare', 'route'])
param phase string = 'prepare'

@description('Existing workload origins. Empty skips fixed-cost edge resources.')
param origins originType[] = []

@description('Additional hostnames redirected to an HTTPS destination.')
param redirects redirectType[] = []

type originType = {
  @minLength(1)
  @maxLength(46)
  name: string
  @minLength(1)
  @maxLength(253)
  originHostName: string
  @minLength(1)
  @maxLength(253)
  originHostHeader: string?
  @minLength(1)
  @maxLength(253)
  zoneName: string
  @minLength(1)
  @maxLength(200)
  label: string
  @minLength(1)
  @maxLength(255)
  healthProbePath: string?
}

type redirectType = {
  @minLength(1)
  @maxLength(37)
  name: string
  @minLength(1)
  @maxLength(253)
  zoneName: string
  @minLength(1)
  @maxLength(200)
  label: string
  @minLength(1)
  @maxLength(46)
  originName: string
  @minLength(1)
  @maxLength(253)
  destinationHost: string
}

type probePathPolicyType = {
  @minLength(1)
  @maxLength(60)
  name: string
  hostNames: string[]
  @minLength(1)
  blockedUriPrefixes: string[]
  excludedUriPrefixes: string[]
}

var hasOrigins = !empty(origins)
var hasRoutes = hasOrigins && phase == 'route'
var customDomainNames = map(concat(origins, redirects), item => replace('${item.label}-${item.zoneName}', '.', '-'))
var customDomainIds = map(customDomainNames, name => resourceId('Microsoft.Cdn/profiles/customDomains', afdName, name))

module afd '../modules/afd-azurefrontdoor.bicep' = if (hasOrigins) {
  name: 'afdName'
  params: {
    name: afdName
    tags: tags
    sku: afdSku
  }
}

module endpoint '../modules/afdendpoint-frontdoorendpoint.bicep' = if (hasOrigins) {
  name: 'afdEndpoint'
  dependsOn: [
    afd
  ]
  params: {
    profileName: afdName
    name: endpointName
  }
}

module waf '../modules/fdfp-frontdoorwafpolicy.bicep' = if (hasOrigins) {
  name: 'wafName'
  params: {
    name: '${replace(replace(afdName, '-afd', ''), '-', '')}fdfp'
    tags: tags
    sku: afdSku
    mode: wafMode
    rateLimitThreshold: wafRateLimitThreshold
    probePathPolicies: wafProbePathPolicies
  }
}

module origin '../modules/afdgroup-frontdoororigin.bicep' = [for item in origins: {
  name: 'afdOrigin-${item.name}'
  dependsOn: [
    afd
  ]
  params: {
    profileName: afdName
    name: item.name
    originHostName: item.originHostName
    originHostHeader: item.?originHostHeader ?? item.originHostName
    healthProbePath: item.?healthProbePath ?? '/'
  }
}]

module domain '../modules/afddomain-frontdoordomain.bicep' = [for item in origins: {
  name: 'afdDomain-${item.name}'
  dependsOn: [
    afd
  ]
  params: {
    profileName: afdName
    zoneName: item.zoneName
    label: item.label
  }
}]

module redirectDomain '../modules/afddomain-frontdoordomain.bicep' = [for item in redirects: if (hasOrigins) {
  name: 'afdRedirectDomain-${item.name}'
  dependsOn: [
    afd
  ]
  params: {
    profileName: afdName
    zoneName: item.zoneName
    label: item.label
  }
}]

module redirectRule '../modules/afdrule-frontdoorredirect.bicep' = [for item in redirects: if (hasRoutes) {
  name: 'afdRedirectRule-${item.name}'
  dependsOn: [
    afd
  ]
  params: {
    profileName: afdName
    name: item.name
    destinationHost: item.destinationHost
  }
}]

module security '../modules/afdsec-frontdoorsecuritypolicy.bicep' = if (hasRoutes) {
  name: 'afdSecurityName'
  dependsOn: [
    domain
    redirectDomain
  ]
  params: {
    profileName: afdName
    name: '${afdName}-waf'
    wafPolicyId: waf!.outputs.id
    domainIds: []
    customDomainIds: customDomainIds
  }
}

module route '../modules/afdroute-frontdoorroute.bicep' = [for (item, i) in origins: if (hasRoutes) {
  name: 'afdRoute-${item.name}'
  dependsOn: [
    endpoint
    security
  ]
  params: {
    profileName: afdName
    endpointName: endpointName
    name: item.name
    originGroupId: origin[i].outputs.originGroupId
    customDomainId: domain[i].outputs.id
  }
}]

module redirectRoute '../modules/afdroute-frontdoorroute.bicep' = [for (item, i) in redirects: if (hasRoutes) {
  name: 'afdRedirectRoute-${item.name}'
  dependsOn: [
    endpoint
    security
    redirectRule
  ]
  params: {
    profileName: afdName
    endpointName: endpointName
    name: 'redirect-${item.name}'
    originGroupId: origin[indexOf(map(origins, entry => entry.name), item.originName)].outputs.originGroupId
    customDomainId: redirectDomain[i]!.outputs.id
    ruleSetIds: [
      redirectRule[i]!.outputs.id
    ]
  }
}]

@description('Front Door profile resource ID.')
output resourceId string = hasOrigins ? afd!.outputs.id : ''

@description('Front Door instance ID for origin restrictions.')
output frontDoorId string = hasOrigins ? afd!.outputs.frontDoorId : ''

@description('Azure-assigned endpoint hostname.')
output endpointHostName string = hasOrigins ? endpoint!.outputs.hostName : ''

@description('Custom domain resource names.')
output customDomainNames array = customDomainNames
