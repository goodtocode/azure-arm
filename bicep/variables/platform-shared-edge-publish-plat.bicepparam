using '../templates/platform-shared-edge-publish.bicep'

param profileName = 'edge-plat-001-afd'
param endpointName = 'edge-plat-001'
// Supply reviewed records after routes, WAF and certificates are verified.
param records = []
