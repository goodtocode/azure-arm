using '../templates/platform-shared-edge-frontdoor.bicep'

// =====================
// Common
// =====================
var tenantIac = 'ScopeOrTenant'
var productIac = 'edge'
var environmentIac = 'plat'
var instanceIac = '001'
param tags = {
  Environment: environmentIac
  CostCenter: '0000'
  project: productIac
  owner: tenantIac
}

// =====================
// Edge RG: {product/purpose}-{env}-{region}-{instance}-rg
// rg: edge-plat-wus2-001-rg
// =====================
param afdName = '${productIac}-${environmentIac}-${instanceIac}-afd'
param afdSku = 'Standard_AzureFrontDoor'
param wafMode = 'Prevention'
param wafRateLimitThreshold = 300
// Environment owners explicitly opt in to host-scoped URI blocking.
param wafProbePathPolicies = []

// One entry per product. Use a separate hostname per product.
param origins = [
  // {
  //   name: 'app'
  //   originHostName: 'app-prod.azurewebsites.net'
  //   customDomainHostName: 'app.example.com'
  // }
]
