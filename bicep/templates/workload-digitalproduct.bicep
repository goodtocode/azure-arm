// =============================================================================
// workload-digitalproduct
// Archetype : Digital product (web, API, SQL, Function App in any combination)
// Modes     : standalone | shared | network   (see README "Modes")
//   standalone - plan, Log Analytics and App Insights are created in this RG.
//   shared     - plan and App Insights already exist in a shared RG (same subscription).
//   network    - shared + regional VNet integration into an existing subnet.
// Zero trust (private endpoints) lives in workload-digitalproduct-zerotrust.
// Components: a component is deployed when its object parameter is supplied.
// Variables : bicep/variables/workload-digitalproduct-<mode>-<env>.bicepparam
// =============================================================================
targetScope = 'resourceGroup'

import { workloadMode, workloadRegion, sharedRef, vnetRef } from '../types/workload-types.bicep'
import { hostingConfig, webConfig, apiConfig, sqlConfig, funcConfig } from '../types/digitalproduct-types.bicep'

@description('Deployment mode. standalone, shared, or network.')
param mode workloadMode

@description('Azure region for all resources in this deployment.')
param location workloadRegion

@description('Resource tags applied to every resource.')
param tags object

@minLength(1)
@maxLength(40)
@description('Application environment name passed to the apps (for example Development, Production).')
param environmentApp string

@description('Plan and Application Insights names, plus the standalone-only settings used to create them.')
param hosting hostingConfig

@description('Shared RG holding the plan and Application Insights. Required when mode is shared or network.')
param shared sharedRef?

@description('Existing subnet for VNet integration. Required when mode is network.')
param vnet vnetRef?

@description('Web App. Omit to skip.')
param web webConfig?

@description('API App. Omit to skip.')
param api apiConfig?

@description('SQL Server and Database. Omit to skip.')
param sql sqlConfig?

@description('Create an owned SQL server. Set false on subsequent deployments to preserve its creation-time authentication.')
param sqlCreateServer bool = true

@secure()
@description('Password required only when creating a SqlAuth server. Supply through an approved secret store.')
param sqlAdministratorPassword string = ''

@description('SQL administrator login override for SqlAuth creation. The pipeline supplies SQL_ADMIN_USER.')
param sqlAdministratorLogin string = ''

@description('Optional owned-server authentication choice supplied by setup. Existing servers retain their declared authentication.')
@allowed(['', 'EntraOnly', 'SqlAuth'])
param sqlAuthentication string = ''

@description('Function App and its storage account. Omit to skip.')
param func funcConfig?

var isStandalone = mode == 'standalone'
var isNetwork = mode == 'network'
var hasWeb = web != null
var hasApi = api != null
var hasSql = sql != null
var hasFunc = func != null
var sharedSubscriptionId = shared.?subscriptionId ?? subscription().subscriptionId
var sharedResourceGroupName = shared.?resourceGroupName ?? resourceGroup().name
var vnetSubscriptionId = vnet.?subscriptionId ?? subscription().subscriptionId

module logModule '../modules/log-loganalyticsworkspace.bicep' = if (isStandalone) {
  name: 'digitalproduct-log'
  params: {
    name: hosting.workspaceName!
    location: location
    tags: tags
  }
}

module appiModule '../modules/appi-applicationinsights.bicep' = if (isStandalone) {
  name: 'digitalproduct-appi'
  params: {
    name: hosting.appiName
    location: location
    tags: tags
    logResourceId: logModule!.outputs.id
  }
}

module planModule '../modules/asp-appserviceplan.bicep' = if (isStandalone) {
  name: 'digitalproduct-asp'
  params: {
    name: hosting.planName
    location: location
    tags: tags
    sku: hosting.?planSku ?? 'F1'
  }
}

resource appiShared 'Microsoft.Insights/components@2020-02-02' existing = if (!isStandalone) {
  name: hosting.appiName
  scope: resourceGroup(sharedSubscriptionId, sharedResourceGroupName)
}

resource planShared 'Microsoft.Web/serverfarms@2023-01-01' existing = if (!isStandalone) {
  name: hosting.planName
  scope: resourceGroup(sharedSubscriptionId, sharedResourceGroupName)
}

resource subnetExisting 'Microsoft.Network/virtualNetworks/subnets@2023-06-01' existing = if (isNetwork) {
  name: '${vnet!.vnetName}/${vnet!.subnetName}'
  scope: resourceGroup(vnetSubscriptionId, vnet!.resourceGroupName)
}

var appiKey = isStandalone ? appiModule!.outputs.InstrumentationKey : appiShared!.properties.InstrumentationKey
var appiConnection = isStandalone ? appiModule!.outputs.Connectionstring : appiShared!.properties.ConnectionString
var planId = isStandalone ? planModule!.outputs.id : planShared!.id
var subnetId = isNetwork ? subnetExisting!.id : ''
var routeAllEnabled = vnet.?routeAllEnabled ?? false
var imagePullEnabled = vnet.?imagePullEnabled ?? false
var contentShareEnabled = vnet.?contentShareEnabled ?? false
var backupRestoreEnabled = vnet.?backupRestoreEnabled ?? false

module apiIdentity '../modules/id-userassignedidentity.bicep' = if (api.?userAssignedIdentityName != null) {
  name: 'digitalproduct-api-identity'
  params: {
    name: api!.userAssignedIdentityName!
    location: location
    tags: tags
  }
}

module apiModule '../modules/api-appservice.bicep' = if (hasApi) {
  name: 'digitalproduct-api'
  params: {
    name: api!.name
    location: location
    tags: tags
    environment: environmentApp
    appiKey: appiKey
    appiConnection: appiConnection
    planId: planId
    userAssignedIdentityId: api.?userAssignedIdentityName != null ? apiIdentity!.outputs.id : ''
    subnetId: subnetId
    vnetRouteAllEnabled: routeAllEnabled
    vnetImagePullEnabled: imagePullEnabled
    vnetContentShareEnabled: contentShareEnabled
    vnetBackupRestoreEnabled: backupRestoreEnabled
    frontDoorId: api.?frontDoorId ?? ''
  }
}

module webIdentity '../modules/id-userassignedidentity.bicep' = if (web.?userAssignedIdentityName != null) {
  name: 'digitalproduct-web-identity'
  params: {
    name: web!.userAssignedIdentityName!
    location: location
    tags: tags
  }
}

module webModule '../modules/web-appservice.bicep' = if (hasWeb) {
  name: 'digitalproduct-web'
  params: {
    name: web!.name
    location: location
    tags: tags
    environment: environmentApp
    appiKey: appiKey
    appiConnection: appiConnection
    planId: planId
    userAssignedIdentityId: web.?userAssignedIdentityName != null ? webIdentity!.outputs.id : ''
    subnetId: subnetId
    vnetRouteAllEnabled: routeAllEnabled
    vnetImagePullEnabled: imagePullEnabled
    vnetContentShareEnabled: contentShareEnabled
    vnetBackupRestoreEnabled: backupRestoreEnabled
    frontDoorId: web.?frontDoorId ?? ''
  }
}

module sqlModule '../modules/sqldb-workloaddatabase.bicep' = if (hasSql) {
  name: 'digitalproduct-sql'
  params: {
    location: location
    tags: tags
    sql: sql!
    createServer: sqlCreateServer
    sqlAdministratorPassword: sqlAdministratorPassword
    sqlAdministratorLogin: sqlAdministratorLogin
    sqlAuthentication: sqlAuthentication
    publicNetworkAccess: sql.?publicNetworkAccess ?? 'Enabled'
    allowAzureServices: sql.?allowAzureServices ?? true
  }
}

// Network mode restricts the Function App storage to the integration subnet.
module storageModule '../modules/st-storageaccount.bicep' = if (hasFunc) {
  name: 'digitalproduct-st'
  params: {
    name: func!.storageName
    location: location
    tags: tags
    sku: func.?storageSku ?? 'Standard_LRS'
    networkDefaultAction: isNetwork ? 'Deny' : 'Allow'
    allowedVirtualNetworkResourceIds: isNetwork ? [subnetId] : []
  }
}

module funcModule '../modules/func-functionsapp.bicep' = if (hasFunc) {
  name: 'digitalproduct-func'
  params: {
    name: func!.name
    location: location
    tags: tags
    environmentApp: environmentApp
    appiKey: appiKey
    appiConnection: appiConnection
    planId: planId
    stName: func!.storageName
    funcRuntime: func.?runtime ?? 'dotnet-isolated'
    funcVersion: func.?version ?? 4
    alwaysOn: func.?alwaysOn ?? false
    subnetId: subnetId
    vnetRouteAllEnabled: routeAllEnabled
    vnetImagePullEnabled: imagePullEnabled
    vnetContentShareEnabled: contentShareEnabled
    vnetBackupRestoreEnabled: backupRestoreEnabled
  }
  dependsOn: [storageModule]
}

@description('Deployment mode that was applied.')
output mode string = mode

@description('Web App resource ID, empty when not deployed.')
output webResourceId string = hasWeb ? webModule!.outputs.id : ''

@description('API App resource ID, empty when not deployed.')
output apiResourceId string = hasApi ? apiModule!.outputs.id : ''

@description('SQL Server resource ID, empty when not deployed.')
output sqlResourceId string = hasSql ? sqlModule!.outputs.serverResourceId : ''

@description('SQL server host for deployment-time bootstrap and migrations.')
output sqlServerHost string = hasSql ? sqlModule!.outputs.serverFullyQualifiedDomainName : ''

@description('SQL database name for deployment-time bootstrap and migrations.')
output sqlDatabaseName string = hasSql ? sqlModule!.outputs.databaseName : ''

@description('SQL database resource ID.')
output sqlDatabaseResourceId string = hasSql ? sqlModule!.outputs.databaseResourceId : ''

@description('SQL server ownership/authentication choice. Empty if no SQL component is deployed.')
output sqlServerKind string = hasSql ? sqlModule!.outputs.serverKind : ''

@description('API managed identity object ID for Azure RBAC, not the service-principal SQL SID.')
output apiPrincipalId string = !hasApi ? '' : api.?userAssignedIdentityName != null ? apiIdentity!.outputs.principalId : apiModule!.outputs.principalId

@description('API user-assigned identity client ID for SQL SID and explicit SqlClient identity selection. Empty for system-assigned identity.')
output apiManagedIdentityClientId string = api.?userAssignedIdentityName != null ? apiIdentity!.outputs.clientId : ''

@description('Web user-assigned identity object ID when configured; otherwise system-assigned object ID.')
output webPrincipalId string = !hasWeb ? '' : web.?userAssignedIdentityName != null ? webIdentity!.outputs.principalId : webModule!.outputs.principalId

@description('Web user-assigned identity client ID. Empty when not configured.')
output webManagedIdentityClientId string = web.?userAssignedIdentityName != null ? webIdentity!.outputs.clientId : ''

@description('API app name for artifact deployment.')
output apiAppName string = hasApi ? api!.name : ''

@description('Web app name for artifact deployment.')
output webAppName string = hasWeb ? web!.name : ''

@description('Actual API HTTPS endpoint, empty when not deployed.')
output apiEndpoint string = hasApi ? 'https://${apiModule!.outputs.defaultHostName}' : ''

@description('Actual web HTTPS endpoint, empty when not deployed.')
output webEndpoint string = hasWeb ? 'https://${webModule!.outputs.defaultHostName}' : ''

@description('Application Insights resource ID, independent of workload naming conventions.')
output applicationInsightsResourceId string = isStandalone ? appiModule!.outputs.id : appiShared!.id
