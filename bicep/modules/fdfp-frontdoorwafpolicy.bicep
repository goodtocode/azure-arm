targetScope = 'resourceGroup'

@description('Name of the WAF policy. 1-128 characters, letters and numbers only, starting with a letter.')
@minLength(1)
@maxLength(128)
param name string

@description('Tags to apply to the WAF policy.')
param tags object = {}

@description('SKU of the Front Door profile. Standard supports custom rules only; managed threat and bot rule sets require Premium.')
@allowed([
  'Standard_AzureFrontDoor'
  'Premium_AzureFrontDoor'
])
param sku string = 'Standard_AzureFrontDoor'

@description('Policy mode. Prevention blocks matching requests; Detection only logs them.')
@allowed([
  'Prevention'
  'Detection'
])
param mode string = 'Prevention'

@description('Version of the Microsoft_DefaultRuleSet managed rule set (OWASP-based).')
@minLength(1)
@maxLength(10)
param defaultRuleSetVersion string = '2.1'

@description('Version of the Microsoft_BotManagerRuleSet managed rule set. Applied only on Premium.')
@minLength(1)
@maxLength(10)
param botManagerRuleSetVersion string = '1.1'

@description('Maximum requests per client IP per minute before blocking. 0 disables the rate limit rule.')
@minValue(0)
@maxValue(100000)
param rateLimitThreshold int = 300

@description('Host-scoped reconnaissance path policies. An empty list disables path blocking.')
param probePathPolicies probePathPolicyType[] = []

type probePathPolicyType = {
  @description('Alphanumeric rule identifier, unique within this policy.')
  @minLength(1)
  @maxLength(60)
  name: string

  @description('Exact public host names to which the policy applies. Empty applies it to every associated host.')
  hostNames: string[]

  @description('Case-insensitive URI prefixes blocked by this policy.')
  @minLength(1)
  blockedUriPrefixes: string[]

  @description('Case-insensitive URI prefixes excluded from this policy.')
  excludedUriPrefixes: string[]
}

var defaultRuleSet = {
  ruleSetType: 'Microsoft_DefaultRuleSet'
  ruleSetVersion: defaultRuleSetVersion
  ruleSetAction: 'Block'
}

var botManagerRuleSet = {
  ruleSetType: 'Microsoft_BotManagerRuleSet'
  ruleSetVersion: botManagerRuleSetVersion
}

var rateLimitRule = {
  name: 'RateLimitPerClientIp'
  priority: 100
  enabledState: 'Enabled'
  ruleType: 'RateLimitRule'
  rateLimitDurationInMinutes: 1
  rateLimitThreshold: rateLimitThreshold
  action: 'Block'
  matchConditions: [
    {
      matchVariable: 'RequestUri'
      operator: 'Contains'
      negateCondition: false
      matchValue: [
        '/'
      ]
    }
  ]
}

var probePathRules = [for (policy, i) in probePathPolicies: {
  name: policy.name
  priority: 10 + i
  enabledState: 'Enabled'
  ruleType: 'MatchRule'
  action: 'Block'
  matchConditions: concat(
    !empty(policy.hostNames) ? [
      {
        matchVariable: 'RequestHeader'
        selector: 'Host'
        operator: 'Equal'
        negateCondition: false
        transforms: [
          'Lowercase'
        ]
        matchValue: policy.hostNames
      }
    ] : [],
    [
      {
        matchVariable: 'RequestUri'
        operator: 'BeginsWith'
        negateCondition: false
        transforms: [
          'Lowercase'
        ]
        matchValue: policy.blockedUriPrefixes
      }
    ],
    !empty(policy.excludedUriPrefixes) ? [
      {
        matchVariable: 'RequestUri'
        operator: 'BeginsWith'
        negateCondition: true
        transforms: [
          'Lowercase'
        ]
        matchValue: policy.excludedUriPrefixes
      }
    ] : [])
}]

resource waf 'Microsoft.Network/frontdoorWebApplicationFirewallPolicies@2024-02-01' = {
  name: name
  location: 'global'
  tags: tags
  sku: {
    name: sku
  }
  properties: {
    policySettings: {
      enabledState: 'Enabled'
      mode: mode
      requestBodyCheck: 'Enabled'
    }
    managedRules: {
      managedRuleSets: sku == 'Premium_AzureFrontDoor' ? [
        defaultRuleSet
        botManagerRuleSet
      ] : []
    }
    customRules: {
      rules: concat(
        rateLimitThreshold > 0 ? [rateLimitRule] : [],
        probePathRules)
    }
  }
}

@description('Resource ID of the WAF policy.')
output id string = waf.id
