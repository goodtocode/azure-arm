using '../templates/platform-shared-edge-redirects.bicep'

param profileName = 'edge-plat-001-afd'
param endpointName = 'edge-plat-001'
// Replace with the existing WAF policy resource ID before deployment.
param wafPolicyId = '/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/example-rg/providers/Microsoft.Network/FrontDoorWebApplicationFirewallPolicies/examplewaf'
param phase = 'prepare'
param origins = []
param redirects = []
