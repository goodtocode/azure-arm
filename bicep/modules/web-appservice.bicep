@description('The name of the App Service Web App. Must be 1-60 characters, using only alphanumeric characters and hyphens.')
@minLength(1)
@maxLength(60)
param name string

@description('The Azure region where the Web App will be deployed.')
param location string

@description('Tags to apply to the Web App resource.')
param tags object = {}

@description('The environment for the Web App. Allowed values: Development, QA, Staging, Production. Default is Development.')
@allowed([
  'Development'
  'QA'
  'Staging'
  'Production'
])
param environment string = 'Development'

@description('The Application Insights instrumentation key for the Web App.')
@minLength(1)
param appiKey string

@description('The Application Insights connection string for the Web App.')
@minLength(1)
param appiConnection string

@description('The resource ID of the App Service Plan.')
@minLength(1)
param planId string

@description('Optional user-assigned managed identity resource ID; the system-assigned identity is retained.')
param userAssignedIdentityId string = ''

@description('The kind of the Web App. Allowed values: api, app, app,linux, functionapp, functionapp,linux. Default is app.')
@allowed([
  'api'
  'app'
  'app,linux'
  'functionapp'
  'functionapp,linux'
])
param kind string = 'app'

@description('The .NET stack version for the Windows Web App. Use v4.8 for .NET Framework, or v6.0/v7.0/v8.0/v9.0/v10.0 for modern .NET. Default is v10.0.')
@allowed([
  'v4.8'
  'v6.0'
  'v7.0'
  'v8.0'
  'v9.0'
  'v10.0'
])
param dotnetVersion string = 'v10.0'

@description('Enable Always On for the App Service')
param alwaysOn bool = false

@description('Enable WebSockets for the App Service')
param websockets bool = true

@description('Resource ID of the existing subnet to integrate the Web App with. Empty string skips VNet integration.')
param subnetId string = ''

@description('Route all outbound traffic through the VNet integration.')
param vnetRouteAllEnabled bool = false

@description('Route container image pull traffic through the VNet integration.')
param vnetImagePullEnabled bool = false

@description('Route content storage traffic through the VNet integration.')
param vnetContentShareEnabled bool = false

@description('Route backup/restore traffic through the VNet integration.')
param vnetBackupRestoreEnabled bool = false

@description('Public network access. Set to Disabled when the app is reached only through a private endpoint.')
@allowed(['Enabled', 'Disabled'])
param publicNetworkAccess string = 'Enabled'

@description('Front Door profile ID. When set, the main site accepts traffic only from that Front Door profile; SCM access remains independently managed.')
param frontDoorId string = ''

resource webAppResource 'Microsoft.Web/sites@2023-12-01' = {
  name: name
  location: location
  kind: kind  
  tags: empty(tags) ? null : tags  
  properties: {    
    serverFarmId: planId
    httpsOnly: true
    publicNetworkAccess: publicNetworkAccess
    virtualNetworkSubnetId: empty(subnetId) ? null : subnetId
    vnetRouteAllEnabled: vnetRouteAllEnabled
    vnetImagePullEnabled: vnetImagePullEnabled
    vnetContentShareEnabled: vnetContentShareEnabled
    vnetBackupRestoreEnabled: vnetBackupRestoreEnabled
    siteConfig: {
      netFrameworkVersion: dotnetVersion
      ftpsState: 'Disabled'
      webSocketsEnabled: websockets
      alwaysOn: alwaysOn
      ipSecurityRestrictionsDefaultAction: empty(frontDoorId) ? 'Allow' : 'Deny'
      ipSecurityRestrictions: empty(frontDoorId) ? null : [
        {
          name: 'Allow Front Door'
          action: 'Allow'
          priority: 100
          ipAddress: 'AzureFrontDoor.Backend'
          tag: 'ServiceTag'
          headers: {
            'X-Azure-FDID': [
              frontDoorId
            ]
          }
        }
      ]
      scmIpSecurityRestrictionsUseMain: false
      appSettings: [
        {
          name: 'APPINSIGHTS_INSTRUMENTATIONKEY'
          value: appiKey
        }
        {
          name: 'APPLICATIONINSIGHTS_CONNECTION_STRING'
          value: appiConnection
        }
        {
          name: 'ASPNETCORE_ENVIRONMENT'
          value: environment
        }
        {
          name: 'WEBSITE_RUN_FROM_PACKAGE'
          value: '1'
        }
      ]
    }
  }
  identity: empty(userAssignedIdentityId) ? {
    type: 'SystemAssigned'
  } : {
    type: 'SystemAssigned, UserAssigned'
    userAssignedIdentities: {
      '${userAssignedIdentityId}': {}
    }
  }
}

@description('Web app resource ID.')
output id string = webAppResource.id

@description('Actual App Service default host name; consumers must not reconstruct it from the app name.')
output defaultHostName string = webAppResource.properties.defaultHostName

@description('System-assigned managed identity object ID. Independent of the sign-in app registration.')
output principalId string = webAppResource.identity.principalId
