targetScope = 'resourceGroup'

@description('Existing Front Door profile name.')
@minLength(3)
@maxLength(63)
param profileName string

@description('Origin group and origin name.')
@minLength(1)
@maxLength(46)
param name string

@description('Origin TLS hostname.')
@minLength(1)
@maxLength(253)
param originHostName string

@description('HTTP Host sent to the origin.')
@minLength(1)
@maxLength(253)
param originHostHeader string = originHostName

@description('HTTPS health probe path.')
@minLength(1)
@maxLength(255)
param healthProbePath string = '/'

resource profile 'Microsoft.Cdn/profiles@2023-05-01' existing = {
  name: profileName
}

resource originGroup 'Microsoft.Cdn/profiles/originGroups@2023-05-01' = {
  parent: profile
  name: name
  properties: {
    loadBalancingSettings: {
      sampleSize: 4
      successfulSamplesRequired: 3
      additionalLatencyInMilliseconds: 50
    }
    healthProbeSettings: {
      probePath: healthProbePath
      probeRequestType: 'GET'
      probeProtocol: 'Https'
      probeIntervalInSeconds: 100
    }
  }
}

resource origin 'Microsoft.Cdn/profiles/originGroups/origins@2023-05-01' = {
  parent: originGroup
  name: name
  properties: {
    hostName: originHostName
    originHostHeader: originHostHeader
    httpPort: 80
    httpsPort: 443
    priority: 1
    weight: 1000
    enabledState: 'Enabled'
    enforceCertificateNameCheck: true
  }
}

@description('Origin group resource ID.')
output originGroupId string = originGroup.id
