using '../templates/platform-shared-edge-staged.bicep'

param tags = {
  Environment: 'plat'
}
param afdName = 'edge-plat-001-afd'
param endpointName = 'edge-plat-001'
param phase = readEnvironmentVariable('EDGE_PHASE', 'prepare')

// Environment owners explicitly opt in to host-scoped URI blocking.
param wafProbePathPolicies = []

// Add real origins only after creating the Azure DNS zones and verifying ownership.
param origins = [
  // {
  //   name: 'website'
  //   zoneName: 'example.com'
  //   label: 'www'
  //   originHostName: 'example.azurestaticapps.net'
  //   healthProbePath: '/'
  // }
]

// Redirect names must be alphanumeric; originName must name an entry in origins.
param redirects = [
  // {
  //   name: 'redirectExample'
  //   zoneName: 'example.org'
  //   label: 'www'
  //   originName: 'website'
  //   destinationHost: 'www.example.com'
  // }
]
