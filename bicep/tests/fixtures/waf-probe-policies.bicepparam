using '../../modules/fdfp-frontdoorwafpolicy.bicep'

param name = 'probePolicy'
param rateLimitThreshold = 0
param probePathPolicies = [
  {
    name: 'ProductionReconnaissance'
    hostNames: [
      'app.example.com'
    ]
    blockedUriPrefixes: [
      '/development'
      '/production'
    ]
    excludedUriPrefixes: [
      '/production/health'
    ]
  }
]
