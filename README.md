
# Azure ARM Bicep Atomic Design Repository

This repository implements an **atomic design** approach for Azure infrastructure-as-code using [Bicep](https://docs.microsoft.com/azure/azure-resource-manager/bicep/overview). It is organized into three main categories:

## Atoms (Modules)
Located in the `bicep/modules/` directory, these are small, reusable Bicep modules representing individual Azure resources (e.g., storage accounts, key vaults, app services). Each module is designed to be composable and independently deployable.

## Organisms (Templates)
Located in the `bicep/templates/` directory, these are higher-level Bicep templates that combine multiple modules (atoms) to define more complex Azure solutions or environments. Organisms orchestrate the deployment of multiple resources as a cohesive unit.

## Variables
Located in the `bicep/variables/` directory, these are `.bicepparam` files that bind a template to one mode and one environment. They only set names, topology references, and feature selections.

---

## Who Uses This Repo

| Repo type | Owner | What it deploys | Templates |
| --- | --- | --- | --- |
| Platform | Cloud / platform engineers | Hub, spokes, and once per spoke shared resources: management RG (App Insights, Log Analytics, App Service plans, Key Vault), network, and the shared AI RG (Foundry and projects) | `platform-*` |
| Workload | Product teams | One home RG per product: web app, API, SQL server and database, optional Azure Function | `workload-*` |

## Modes

Every workload is deployed in one of four modes. The mode decides where shared resources come from and how traffic reaches the apps. It does not decide which components are deployed.

| # | Mode | Home RG contains | Reuses from another RG (same subscription) | Networking | Template |
| --- | --- | --- | --- | --- | --- |
| 1 | `standalone` | Everything: plan, Log Analytics, App Insights, apps, SQL, Function | Nothing (Microsoft Entra ID only) | Public Azure defaults | `workload-<archetype>` |
| 2 | `shared` | Apps, SQL, Function and its storage | App Service plan, App Insights (spoke mgmt RG) | Public Azure defaults | `workload-<archetype>` |
| 3 | `network` | Same as `shared` | Same as `shared`, plus an existing VNet subnet | Regional VNet integration, storage limited to the subnet | `workload-<archetype>` |
| 4 | `zerotrust` | Same as `network`, plus a private endpoint per app, SQL server and storage sub-resource | Same as `network`, plus a private endpoint subnet and Private DNS zones | Private endpoints, public access disabled, all outbound traffic through the VNet | `workload-<archetype>-zerotrust` |

Modes 1 to 3 share one template because they differ only in where the plan and App Insights come from and whether a subnet is supplied. Mode 4 needs private endpoints, DNS, and public access switched off on every resource, so it gets its own template instead of adding conditions to the others. Both templates import the same component types from `bicep/types/digitalproduct-types.bicep`, so a product moves from mode 3 to mode 4 by changing the variables file, not the component settings. Mode 4 does not yet cover Application Insights over Private Link or inbound routing through Front Door or Application Gateway, and it must be deployed from a runner inside the VNet. SQL ownership/authentication is independent of these modes: standalone hosting can create its product database on an existing server.

The platform side supports modes 2 to 4 by providing the spoke management RG, the spoke network RG, and the shared AI RG. Mode 2 does not need a hub or VNet, only the spoke management resources.

### Archetypes

An archetype says what kind of workload the home RG holds. Each archetype has its own template pair, component types, and the modes it supports.

| Archetype | Holds | Modes | Templates |
| --- | --- | --- | --- |
| `digitalproduct` | A digital product: web, API, SQL, Function in any combination | standalone, shared, network, zerotrust | `workload-digitalproduct`, `workload-digitalproduct-zerotrust` |
| `usermachines` | Machines for people: developer boxes, desktops, VDI-style VMs. Not a digital product | standalone, network, zerotrust | `workload-usermachines`, `workload-usermachines-zerotrust` |

For `usermachines` the modes mean:

| Mode | Meaning |
| --- | --- |
| `standalone` | Own VNet, subnet and NSG in the home RG. A public IP per machine is optional. |
| `network` | Machines join an existing spoke subnet. Never a public IP. |
| `zerotrust` | `network` plus Trusted Launch, encryption at host, Microsoft Entra ID login. Reach machines through Bastion. |

`shared` is not offered for `usermachines` because a VM always needs a subnet, so there is nothing to share without a network. The validator enforces the modes each archetype supports.

## Slot system

Template and variables names are built from fixed slots. `scripts/validation/Test-IacConventions.ps1` enforces them.

| File | Pattern | Example |
| --- | --- | --- |
| Workload template | `workload-{archetype}[-zerotrust].bicep` | `workload-digitalproduct.bicep` |
| Workload variables | `workload-{archetype}-{mode}-{env}.bicepparam` | `workload-digitalproduct-shared-dev.bicepparam` |
| Platform template | `platform-(hub\|spoke\|shared)-{capability}[-{variant}].bicep` | `platform-shared-mgmt.bicep`, `platform-shared-edge-frontdoor.bicep` |
| Platform variables | `platform-{template name}-{env}.bicepparam` | `platform-shared-mgmt-dev.bicepparam` |

| Slot | Allowed values |
| --- | --- |
| `archetype` | `digitalproduct` (web, API, SQL, Function) or `usermachines` (user VMs, VDI-style desktops) |
| `mode` | `standalone`, `shared`, `network`, `zerotrust` |
| `env` | `dev`, `test`, `stage`, `prod`; `plat` for platform files that are not tied to an environment |
| `scope` (platform only) | `hub`, `spoke`, or `shared`. See below. |
| `capability` | What the template provides: `network`, `mgmt`, `edge`, `ai`, `analytics` |
| `variant` | Optional route or flavor of the capability: `publicroute`, `zerotrust`, `frontdoor`, `appgateway`, `foundry`, `ollama` |

### Platform vs workload prefix

The first word says who owns the deployment and where it lands.

| Prefix | Owner | Lands in | Naming |
| --- | --- | --- | --- |
| `platform-` | Platform engineers | Platform or spoke subscriptions and resource groups shared by many products | `platform-{scope}-{capability}[-{variant}]` |
| `workload-` | One product team | One home resource group for one product | `workload-{archetype}[-zerotrust]`, with the mode in the variables file |

### Scope slot: `hub`, `spoke` and `shared`

The scope slot of a platform template says how it relates to the hub-and-spoke network.

| Scope | Meaning | Needs a hub or spoke VNet | Typical target |
| --- | --- | --- | --- |
| `hub` | Part of the hub: central connectivity and controls | Creates or extends the hub VNet | Platform (hub) management group or subscription |
| `spoke` | Part of a spoke: onboarded to a spoke VNet and peered to the hub | Yes, a spoke VNet and subnet | Spoke management group or subscription |
| `shared` | Not part of hub and spoke. Complements `standalone`: deployable with no hub, no spoke, and no VNet | No | Any subscription |

Use `shared` for capabilities that do not depend on a VNet, such as Azure Front Door and Azure AI Foundry with public access. A capability that has both forms gets two templates, for example `platform-shared-ai-foundry` and `platform-spoke-ai-foundry`. `hub` and `spoke` mean the template is integrated with hub-and-spoke networking, so a repo that has no hub and spoke yet can still use every `shared` template and every `workload-` template in `standalone` mode. Shared platform resource groups such as management, AI and edge are `shared` (for example `platform-shared-mgmt`); a standalone product has no platform templates.

This `shared` scope is about topology. It is not the workload `shared` mode, which is about where the App Service plan and App Insights come from.

Rules the validator checks:

- The `using` line must point at an existing template.
- A workload variables file's `mode` slot must match `param mode`, `zerotrust` must use the `-zerotrust` template, and the mode must be one the archetype supports.
- A platform variables file must be the template name plus `-{env}`.
- Every template and variables file must compile.

To add a new archetype, add a template named `workload-{archetype}.bicep` (plus `-zerotrust` if needed), a `bicep/types/{archetype}-types.bicep`, register the archetype and its modes in `$workloadArchetypes` and `$archetypeModes` in the validator, and add one variables file per mode.

## Bundles

A bundle is the set of templates, variables and pipelines deployed together for one maturity phase. Each phase adds to the previous one; nothing is redesigned or replatformed. Pick the phase that matches the customer and deploy only its bundle. This repository contains every template; a customer's own repo copies only the templates of its phase (see `github-actions` for the matching pipelines).

### Resource group slot

Resource groups are named `{product}-{env}-{region}-{instance}-rg`, for example `crucible-dev-wus2-001-rg`, `mgmt-dev-wus2-001-rg` and `edge-plat-wus2-001-rg`. There is no tenant prefix. Use `plat` for platform-subscription groups and `dev`, `prod` for environments. Resource names inside follow `{product}-{env}-{region}-{instance}-{type}`.

| Phase | Goal | Subscriptions | Resource groups | Templates deployed | Pipelines |
| --- | --- | --- | --- | --- | --- |
| 1. Cloud native startup | Ship fast with minimal operations | 1 | `shared-dev-...`, `{product}-dev-...` | `workload-digitalproduct` (`standalone` mode: workspace, App Insights, plan, web, API, SQL); optional `platform-shared-edge-frontdoor`, `platform-shared-ai-foundry` | `PRODUCT-standalone-iac.yml` |
| 2. Subscription segmentation | Separate platform, development and production | 3 (platform, development, production) | `edge-plat-...`; `mgmt-dev-...`, `{product}-dev-...`; `mgmt-prod-...`, `{product}-prod-...` | `platform-shared-edge-frontdoor` (platform); `platform-shared-mgmt` per environment (workspace created locally); `workload-digitalproduct` in `shared` mode per product | `platform-shared-edge-iac.yml`, `platform-shared-mgmt-iac.yml`, `PRODUCT-iac.yml` |
| 3. Enterprise network foundation | Network boundaries and shared operations | 3 | Phase 2 plus `network-plat-...`, `mgmt-plat-...`, `network-dev-...`, `network-prod-...` | Phase 2 plus `platform-hub-network-publicroute`, `platform-hub-mgmt`, `platform-spoke-network-publicroute`; `platform-shared-mgmt` points at the hub workspace; workloads move to `network` mode | `platform-hub-iac.yml`, `platform-spoke-iac.yml` |
| 4. Zero trust private services | Private endpoints, public access disabled | 3 | Same as Phase 3 | `platform-hub-network-zerotrust`, plus workloads in `zerotrust` mode (`workload-digitalproduct-zerotrust`) | Phase 3 pipelines with the zero-trust templates |

Within a phase, public ingress is one of two routes and they are not mixed: `platform-shared-edge-frontdoor` (default, needs no VNet) or `platform-hub-edge-appgateway` (Application Gateway WAF, Azure Firewall and optional DDoS IP Protection in the hub VNet, Phase 3 and up).

Phase 2 notes:

- AI resources belong to the product that uses them (for example in `crucible-dev-...`), not a shared AI group, unless several products share models or you need central AI governance.
- Phase 2 and Phase 3 use the same `platform-shared-mgmt` template. Leave `hubMgmtResourceGroupName` empty to create the Log Analytics workspace in the same group (Phase 2). Set it to use the platform workspace (Phase 3).
- `platform-hub-mgmt` (Sentinel-enabled workspace) is only needed from Phase 3.

## Module naming

Modules are named `{abbreviation}-{resource}.bicep`. Abbreviations follow the Cloud Adoption Framework (CAF) resource abbreviations where one exists, for example `log-loganalyticsworkspace`, `appi-applicationinsights` and `kv-keyvault`. `log-sentinelworkspace` is the Sentinel-enabled workspace, which composes `log-loganalyticsworkspace`.

## Bicep folder

```text
bicep/
  modules/     atoms: one resource or tightly scoped capability, named {abbreviation}-{resource}.bicep
  templates/   organisms: compose modules for one platform scenario or workload archetype
  types/       user-defined types imported by templates (workload-types, digitalproduct-types, usermachines-types)
  variables/   .bicepparam files, one per template, mode, and environment
```

How a workload template is configured (`workload-digitalproduct`):

- `mode` selects standalone, shared, or network.
- `hosting` names the App Service plan and App Insights. Standalone mode creates them (with `planSku` and `workspaceName`); the other modes look them up.
- `shared` points to the RG that already holds the plan and App Insights (modes 2 and 3).
- `vnet` points to an existing subnet (mode 3).
- `web`, `api`, `sql`, and `func` are each optional objects. Supply one to deploy that component; omit it to skip.

App Service plan names omit the SKU; configure the SKU on the plan itself. Shared modes reference an existing plan, so provision it with a SKU compatible with the selected mode before deploying. Changing an existing plan's name creates a separate Azure resource rather than renaming it; verify app moves and retire the old plan only after migration.

Example variables file (mode 2, API and SQL only):

```bicep
using '../templates/workload-digitalproduct.bicep'

param mode = 'shared'
param location = 'westus2'
param environmentApp = 'Development'
param tags = { Environment: 'dev', CostCenter: '0000' }
param shared = { resourceGroupName: 'ScopeOrTenant-mgmt-dev-wus2-001-rg' }
param hosting = {
  appiName: 'mgmt-dev-wus2-001-appi'
  planName: 'mgmt-dev-wus2-001-asp'
}
param api = { name: 'PRODUCT-dev-wus2-001-api', userAssignedIdentityName: 'PRODUCT-dev-wus2-001-api-id' }
param sql = {
  serverName: 'PRODUCT-dev-wus2-001-sql'
  databaseName: 'PRODUCT-dev-wus2-001-sqldb'
  server: {
    kind: 'EntraOnly'
    administrator: {
      login: 'SQL Administrators'
      objectId: readEnvironmentVariable('SQL_ENTRA_ADMIN_GROUP_OBJECT_ID')
      tenantId: readEnvironmentVariable('AZURE_TENANT_ID')
    }
  }
}
```

Compile checks write no files:

```sh
az bicep build --stdout --file bicep/templates/workload-digitalproduct.bicep
az bicep build-params --stdout --file bicep/variables/workload-digitalproduct-shared-dev.bicepparam
```

## Scripts

PowerShell scripts under `scripts/` automate the work around the templates. The hub-and-spoke scripts locate templates and variables themselves (`bicep/` here, `.azure/` in consumer repos), so they run from any folder. In a consumer repo the same folders live under `.azure/scripts/`.

| Folder | Purpose |
| --- | --- |
| `scripts/validation/` | `Test-IacConventions.ps1` checks the slot system and compiles every template and variables file; run it before every commit and in CI. `Sync-TemplateScripts.ps1` compares a consumer repo's scripts folder with this one and, with `-Apply`, updates it and removes retired scripts. |
| `scripts/hub-and-spoke/` | `New-PlatformHub.ps1` deploys the hub mgmt and network templates, `New-PlatformSpoke.ps1` deploys a spoke's network and mgmt templates (and AI with `-IncludeAi`), and `New-VnetPeering.ps1` peers a spoke VNet with the hub. Each runs what-if first (`-WhatIfOnly` stops there) and reads region and instance from the variables files, so names match the templates. |
| `scripts/New-EntraDotnetSolution.ps1` | Orchestrator for a .NET solution: calls `entra/New-EntraAppRegistration.ps1` for the API, Web and optional E2E registrations, then writes each project's dotnet user-secrets. |
| `scripts/entra/` | Microsoft Entra only (no dotnet, no Key Vault): `New-EntraAppRegistration.ps1` creates or reconciles one registration idempotently, `Grant-EntraConsent.ps1` grants admin consent, `Test-EntraAppRegistration.ps1` checks redirect URIs, scopes and consent. |
| `scripts/dotnet/` | Local project configuration: `Set-DotnetUserSecret.ps1` writes user-secrets, `Sync-DotnetUserSecretKeyVault.ps1` copies them to or from Key Vault. |
| `scripts/lib/` | Helpers the scripts above dot-source (`Entra.Common.ps1`, `Dotnet.Common.ps1`, `Platform.Common.ps1`). |
| `scripts/tests/` | Pester tests for the helper functions and script conventions. Run `Invoke-Pester ./scripts/tests` (Pester 5 or later). |

`New-EntraDotnetSolution.ps1` accepts optional `-E2EAdditionalApiRoles` with `-IncludeE2E`.
It adds enabled, application-only roles to the API and grants them to the existing E2E
identity alongside `Asset.Automation`, preserving unrelated permissions and existing registrations.
No additional roles are requested by default.

For a workforce-tenant hosted application, `New-EntraDotnetSolution.ps1` also supports
`-SkipProjectConfiguration -PassThru` to reconcile registrations without writing local
settings or generating hosted credentials. `-DownstreamApiClientId` and
`-DownstreamApiScopes` add a delegated API-to-API permission; tenant-wide consent requires
`-AutoConsent`. Local API callers that need a confidential credential can explicitly use
`New-EntraAppRegistration.ps1 -Type Api -AllowApiClientSecret` with the secret options.
Existing confidential-client and External ID flows remain available.

After IaC, `entra/Set-HostedManagedIdentityFederation.ps1` validates the attached web UAMI
and optionally the API UAMI before reconciling application trust. The registration and
UAMI must be in the same workload tenant. It uses UAMI principal IDs for trust and client
IDs for runtime selection; it does not change GitHub deployment federation, remove old
credentials, or authorize SQL. An API-to-API delegated call still needs OBO and the target
API's delegated consent; federation does not itself grant application access.

---

## Key Features

- **Atomic Design**: Promotes reusability, maintainability, and clarity by separating infrastructure into atoms (modules) and organisms (templates).
- **Validation**: Supports validation of deployments using Azure's deployment group what-if operation, allowing you to preview changes before applying them.
- **Deployment**: Deploys resources using `az deployment group create` for robust, repeatable, and auditable infrastructure provisioning.

---

## Architecture Conventions

This repository uses **Platform** and **Workload** terminology for Azure infrastructure. The term **Landing Zone** is reserved for broader CAF and Enterprise Scale Architecture discussions and is not used as a Bicep deployment prefix.

### Ownership

- **Platform**: Enterprise-managed foundational services and controls shared across products, including networking, connectivity, DNS, firewalls, monitoring, identity integrations, App Configuration, Key Vault, and shared AI services.
- **Workload**: Resources owned by one product, application, bounded context, or business capability, including web apps, API apps, Functions, App Service plans, and product databases.
- **Hub** and **Spoke**: Network topology terms. The hub provides centralized connectivity and controls; spokes are workload or platform deployments connected to the hub.
- **Shared**: A platform deployment that is not part of hub and spoke. It needs no hub or spoke VNet, so it complements `standalone` and works without any hub-and-spoke architecture. Use the `platform-shared-` prefix for these. This is separate from the workload `shared` mode, which only means the App Service plan and App Insights are consumed from another resource group.
- **Standalone**: A fully self-contained deployment boundary where the complete product stack is installed into one home resource group. Microsoft Entra ID is the only expected enterprise dependency.

### Deployment Models

#### Hub and Spoke

Use hub-and-spoke when the deployment must participate in enterprise networking, segmentation, private connectivity, or centralized security controls.

Platform hub responsibilities include:

- Hub VNets and shared connectivity
- DNS and private DNS zones
- Firewalls, application gateways, and route tables
- Network security controls
- Shared monitoring and management services

Spoke deployments are expected to be onboarded to a VNet and subnet. A spoke template may therefore require hub or delegated subnet resource IDs. Spoke resources include product web apps, APIs, Functions, storage, Key Vaults, Service Bus, SQL, and network-enabled AI services.

#### Shared

Use shared when a platform capability must work without hub-and-spoke networking, for example a Front Door profile or an Azure AI Foundry account with public access. Shared templates do not reference a hub or spoke VNet.

Examples include:

- `platform-shared-*`: Azure Front Door, Azure AI Foundry, Azure OpenAI or Ollama services that are deployed without VNet integration.
- `workload-{archetype}`: A product stack in the home resource group. In its `shared` and `network` modes it consumes pre-existing platform services from another resource group. The current archetype is `workload-digitalproduct`.

Some shared capabilities have a corresponding spoke template. For example, the repository contains both the default-install [platform-shared-ai-ollama.bicep](bicep/templates/platform-shared-ai-ollama.bicep) and the network-enabled [platform-spoke-ai-ollama.bicep](bicep/templates/platform-spoke-ai-ollama.bicep).

### Default and Restricted Module Settings

Reusable modules default to portal-style public deployment settings: public network access is enabled, network ACLs allow traffic, and compatible local authentication remains available. `platform-hub-*`, `platform-spoke-*`, and `workload-digitalproduct` in network mode explicitly override those defaults where the resource supports network restriction or identity-based access.

Restricted settings are only complete when the deployment also supplies the required connectivity. Private Key Vault, App Configuration, Storage, Application Insights, Foundry, and Ollama settings require the appropriate VNet/subnet rules, private endpoints, private DNS zones, managed identities, or RBAC assignments. A template must not disable public access without providing a supported private access path.

#### Standalone

Use standalone when all application and operational resources required by the product stack are installed into one home resource group. A standalone deployment may use public Azure defaults, but it must not rely on separately managed App Insights, Key Vault, App Configuration, Foundry, Ollama, Azure OpenAI, hub networking, or spoke networking.

Standalone is a resource-group ownership boundary, not a synonym for private networking. Shared and standalone templates may both use public Azure defaults; the distinction is whether required resources are consumed externally or installed locally.

### Naming

#### Core Conventions

Resource group and resource names use five slots, in order, joined by hyphens: `{product}-{env}-{region}-{instance}-{type}`.

| Slot | Meaning | Example |
| --- | --- | --- |
| `product` | The product or platform service (`mgmt`, `ai`, `network`, `edge`, or a product name) | `mgmt` |
| `env` | `dev`, `test`, `stage`, `prod`, or `plat` for the platform subscription | `dev` |
| `region` | Short region code | `wus2` |
| `instance` | Three-digit instance number, constant within a repository | `100` |
| `type` | Short resource type abbreviation, based on the CAF abbreviation; `rg` for resource groups | `appi` |

There is no tenant, owner or scope prefix. `hub`, `spoke` and `shared` appear only in template and variables file names. Examples: `mgmt-dev-wus2-100-rg`, `network-plat-wus2-100-vnet`, `crucible-prod-wus2-100-web`. See [Azure CAF IaC Conventions](docs/governance/azure-caf-iac-conventions.md#core-conventions) for the exceptions (Key Vault, Front Door, storage).
Template and variables file names follow the slot system described in [Slot system](#slot-system):

```text
workload-{archetype}[-zerotrust].bicep
platform-(hub|spoke|shared)-{capability}[-{variant}].bicep
workload-{archetype}-{mode}-{env}.bicepparam
platform-{template name}-{env}.bicepparam
```

The workload archetype describes what the product is (`digitalproduct`), and the mode describes how it is hosted (`standalone`, `shared`, `network`, `zerotrust`). Components such as web, API, SQL, and Function App are switched on by supplying their object in the variables file, never by creating another template.

## Why This Repo Is Useful (What Is In It For Me?)

This repository helps you stand up production-ready Azure foundations faster, with less copy-paste and fewer one-off templates.

- **Faster time to first deployment**: Start from opinionated templates instead of building every resource definition from scratch.
- **Safer changes in shared environments**: Use `what-if` before deployment to reduce infrastructure drift and surprise breakage.
- **Composable architecture**: Reuse modules across workloads so web, API, and AI stacks stay consistent.
- **Clear evolution path**: Use shared when platform services already exist in another resource group, standalone when the product must install its complete stack locally, and hub-and-spoke when security, segmentation, and scale requirements require network onboarding.

### High-Value Modules You Can Reuse

- **AI Foundry**: `bicep/modules/aif-foundry.bicep` for Azure AI Foundry hub/project/model deployment with integration-friendly outputs.
- **Azure OpenAI**: `bicep/modules/oai-azureopenai.bicep` for a standalone Azure OpenAI account with typed model deployments.
- **Web and API apps**: `bicep/modules/web-appservice.bicep` and `bicep/modules/api-appservice.bicep` for common App Service hosting patterns.
- **App Service plans**: `bicep/modules/asp-appserviceplan.bicep` to standardize compute sizing and hosting tiers.
- **SQL foundation**: `bicep/modules/sql-sqlserver.bicep` and `bicep/modules/sqldb-sqldatabase.bicep` are the server and database atoms; `bicep/modules/sql-sqlserverdatabase.bicep` is the combined server and database module the workload templates use.
- **Operational baseline**: `bicep/modules/appi-applicationinsights.bicep`, `bicep/modules/log-loganalyticsworkspace.bicep` (`log-sentinelworkspace.bicep` wraps it and adds Sentinel onboarding), and `bicep/modules/kv-keyvault.bicep` for observability and secrets.
- **Virtual machines**: `bicep/modules/vm-virtualmachine.bicep`, `nic-networkinterface.bicep`, and `pip-publicipaddress.bicep` for user machines.

### Template Tracks by Architecture Style

- **Shared platform templates (default installs without VNet/SNet onboarding)**:
	`bicep/templates/platform-shared-ai-foundry.bicep`,
	`bicep/templates/platform-shared-ai-ollama.bicep`
- **Workload templates (one per archetype; mode and components set in the variables file)**:
	`bicep/templates/workload-digitalproduct.bicep` (modes: standalone, shared, network), `bicep/templates/workload-digitalproduct-zerotrust.bicep` (mode: zerotrust),
	`bicep/templates/workload-usermachines.bicep` (modes: standalone, network), and `bicep/templates/workload-usermachines-zerotrust.bicep` (mode: zerotrust)
- **Hub templates (shared platform services)**:
	`bicep/templates/platform-hub-mgmt.bicep`,
	`bicep/templates/platform-hub-network-publicroute.bicep`,
	`bicep/templates/platform-hub-network-zerotrust.bicep` (variables: `platform-hub-network-zerotrust-plat.bicepparam`)
- **Spoke templates (workload isolation and scale-out)**:
	`bicep/templates/platform-shared-mgmt.bicep`,
	`bicep/templates/platform-spoke-network-publicroute.bicep`,
	`bicep/templates/platform-spoke-ai-ollama.bicep`,
	`bicep/templates/platform-spoke-ai-foundry.bicep`

If you are deciding where to begin, use the `standalone` mode when the product must install its complete stack into one home resource group. Use `shared` when the platform already owns the plan and App Insights in another resource group of the same subscription. Use `network` when the apps also need VNet integration, and `zerotrust` when private endpoints are required.

### Spoke Subscription and Environment Model

A spoke is a deployment boundary, not a single global instance. Deploy one or more spokes for the environments or ownership boundaries that require isolation, such as:

- Development and test
- Production
- A subsidiary tenant
- A large product or business capability

Each spoke may have its own subscription, resource group, VNet, subnet, Foundry hub, project, model deployments, private endpoint, RBAC assignments, quotas, and diagnostics. The same template can be deployed repeatedly with different parameter files. A shared platform service can remain centralized when cross-spoke access is acceptable; a spoke Foundry hub should be created per spoke when data residency, quota isolation, tenant isolation, or network boundaries require it.

---

## Usage

### 1. Validate a Deployment (What-If)

Preview the impact of a deployment without making changes:

```sh
az deployment group what-if \
	--resource-group <your-resource-group> \
	--template-file <path-to-template.bicep> \
	--parameters <parameters-file>
```

### 2. Deploy to a Resource Group

Deploy a Bicep template (organism) to your Azure resource group:

```sh
az deployment group create \
	--resource-group <your-resource-group> \
	--template-file <path-to-template.bicep> \
	--parameters <parameters-file>
```

### 3. Supply Identity Configuration and Per-Run Overrides

The edge template defaults to Standard Front Door with custom-rule WAF and a configurable
300 requests/client-IP/minute rate limit. Managed threat/bot rule sets are Premium-only.
Reconnaissance URI blocking is opt-in and defaults to an empty policy list. Consumers
define host-scoped `wafProbePathPolicies` in their own variables files, with an
include list in `blockedUriPrefixes` and a narrower exception list in
`excludedUriPrefixes`. Matching uses lowercase request values and exact public host
names; an empty host list intentionally scopes a policy to every associated host.
The starter does not assume Node, React, Python, PHP, WordPress, or any organization
specific routes. In particular, `/development`, `/production`, and technology paths
belong in a consuming environment's variables only after confirming they are not
legitimate routes. A blocked count or 404 count is evidence for investigation, not by
itself proof that a request family should be denied.
Front Door permits at most 10 match values in one custom-rule condition. The reusable
module expands host and blocked-prefix lists into deterministic rule chunks of 10, and
expands exclusion lists into negated chunks, so an environment list may exceed 10 without
changing OR/NOT semantics or generating a service-invalid WAF policy.
Empty `origins` skips new profile/WAF creation, avoiding the fixed profile base fee; it never
deletes an existing profile. Standard is approximately USD 35/month and Premium USD 330/month
before request/transfer and any separate WAF charges. An existing Premium profile cannot be
downgraded in place. Keep edge disabled until it has a real ingress purpose, and restrict origins
to the selected Front Door profile before treating WAF as a protection boundary. Retain app auth/TLS.

For new shared-edge installations, use `platform-shared-edge-staged` and its matching
`-plat.bicepparam` instead of the legacy one-endpoint-per-origin example. It uses one
endpoint, a separate origin group and route per hostname, managed certificates, and WAF
associations. Its empty origin list creates no profile. The parameter file contains
commented examples using reserved example domains.

1. Prepare owned Azure DNS zones with `platform-shared-dns`; migrate and verify existing
   records and registrar delegation separately. Preserve DNSSEC continuity if enabled.
2. Set origin hostnames and public zone/label pairs in the staged parameters. Bind each
   App Service public hostname with its required `asuid` DNS ownership record before
   setting `originHostHeader` to the public hostname. Static Web Apps normally retain
   their Azure origin Host. Origin TLS name checking remains enabled.
3. Run `prepare` and wait for every custom domain to be approved; run `route` and verify
   WAF associations, certificates, application health and authentication. The template
   creates validation TXT records but does not print their values.
4. For additional redirects on an existing edge, use `platform-shared-edge-redirects`
   with `prepare`, then `route`. Include **all** existing protected custom domains in
   `origins`; the route phase replaces the shared security policy's association list.
   Redirect rules return HTTPS 301 and preserve paths and queries.
5. After verification, use `platform-shared-edge-publish` to publish non-apex CNAMEs
   without redeploying the edge. Review every what-if; provider-managed fields may
   appear as differences. The separate staged workflow example in `github-actions`
   performs approval, WAF and HTTP checks before publication.
6. Migrate backend callers, setup and monitoring to public routes and test sign-in and
   sign-out before restricting origins. Set the digital-product `frontDoorId` on web
   and API components to allow `AzureFrontDoor.Backend` with the matching
   `X-Azure-FDID` and deny unmatched application traffic. The App Service modules keep
   SCM restrictions independent. Static Web Apps require Standard and their own
   forwarding-gateway configuration. Verify public traffic, direct-origin denial and
   deployment access in each workload.

The apex is intentionally excluded: do not cut it over until its certificate renewal and
DNS strategy are verified. Standard WAF has custom rules only; managed rules require Premium.

For the automated consumer setup, copy the complete `bicep/modules`, `bicep/types`,
`bicep/templates`, and selected `bicep/variables` folders into `.azure/`, and `scripts/`
into `.azure/scripts/`. The companion `github-actions` repository supplies the root
`Initialize-Installation.ps1`, `.github/scripts/setup`, CD helpers, and workflows.
The source modules and helpers include creation-time authentication selection, ordinary
same-mode updates, API managed identity, safe user-secret persistence, and database-user
provisioning. Product-specific localhost ports are supplied explicitly by the installer.
Standalone deployments create their hosting dependencies; shared deployments reference an
already provisioned management stack. These dependencies are not created by the installer itself.

Digital-product examples create an Entra-only SQL server, an administrator **group in the workload tenant**, and an API user-assigned managed identity. They do not create that group or change External ID sign-in registrations. Replace the example GUID placeholders before deployment; placeholders are only for offline compilation.

| Variable | Used by | Parameter |
| --- | --- | --- |
| `SQL_ENTRA_ADMIN_GROUP_OBJECT_ID` | Entra-only digital-product examples | `sql.server.administrator.objectId` (existing group object ID) |
| `AZURE_TENANT_ID` | Entra-only digital-product examples | `sql.server.administrator.tenantId` (workload tenant, not necessarily External ID tenant) |
| `VM_ADMIN_PASSWORD` | `workload-usermachines-*` | `adminPassword` |

Set the non-secret administrator IDs for the session, then deploy. Use a named deployment so app CD can read its output contract.

```powershell
$env:SQL_ENTRA_ADMIN_GROUP_OBJECT_ID = '<workload-sql-admin-group-object-id>'
$env:AZURE_TENANT_ID = '<workload-tenant-id>'

az deployment group create `
    --name workload-digitalproduct `
	--resource-group <your-resource-group> `
	--template-file bicep/templates/workload-digitalproduct.bicep `
	--parameters bicep/variables/workload-digitalproduct-shared-dev.bicepparam
```

`sql.server.kind` is a discriminated choice:

- `EntraOnly`: create a server using `administrator: { login, objectId, tenantId }`, without a SQL administrator password.
- `SqlAuth`: create a server using `administratorLogin`; supply the top-level secure `sqlAdministratorPassword` separately. Never put passwords inside `sql` or deployment outputs.
- `Existing`: reference `resourceGroupName`, optional `subscriptionId`, and optional `authentication` (`EntraOnly` by default or `SqlAuth`), creating only the product database there. Its region comes from the existing server. The owner must authorize database provisioning and access; the workload never changes server settings. Adopting an existing product database requires an explicit review.

`api.userAssignedIdentityName` is optional. Omit it to retain the existing system-assigned identity; set it to create a dedicated workload-owned UAMI with a stable client ID. No identity is shared between products by default. `apiPrincipalId` is for Azure RBAC; `apiManagedIdentityClientId` is for SqlClient identity selection and service-principal SQL SID, and is empty for system-assigned identity.

Both digital-product templates also accept optional `web.userAssignedIdentityName`. When
specified, the web app keeps its system-assigned identity and attaches a dedicated UAMI.
`webPrincipalId` then identifies that UAMI, and `webManagedIdentityClientId` selects it at
runtime. When omitted, the principal output remains system-assigned and the client ID is
empty. Use distinct web and API identities for separate application trusts.

Resource deployment does **not** authorize the identities in SQL. After infrastructure creation, run the following as an already authorized SQL Entra administrator/bootstrap principal (Azure CLI login and SqlServer PowerShell module 22+ required):

```powershell
.\scripts\sql\Set-AzureSqlManagedIdentityUsers.ps1 `
    -ServerHost '<sqlServerHost output>' -DatabaseName '<sqlDatabaseName output>' `
    -RuntimeName '<apiAppName output>' -RuntimeClientId '<apiManagedIdentityClientId output>' `
    -MigrationName 'product-migrations' -MigrationClientId '<github-oidc-app-client-id>'
```

The bootstrap uses explicit client IDs for service-principal SIDs (`TYPE = E`), avoiding Graph display-name resolution. User/group object IDs are different identifiers. Runtime receives database DML roles; migration receives DML plus `db_ddladmin`, never `db_owner`. Existing name/SID conflicts or elevated runtime grants fail explicitly. Product-specific migrations needing additional permissions require a reviewed grant by the administrator, not runtime elevation.

The output contract includes app names, Application Insights resource ID, SQL host/database/resource ID/kind, and identity IDs. App deployment reads these outputs instead of guessing resource names. Runtime SqlClient uses `Authentication=Active Directory Managed Identity` with the UAMI client ID as `User Id`; migration uses its existing Azure CLI/OIDC identity.

LocalDB/SQL Server Windows authentication and local clone/debug scripts are unchanged. A laptop does not require an Azure managed identity. This resource/bootstrap slice does not remove existing AI keys or confidential-client secrets.

Owned SQL servers select authentication at creation. Changing authentication or the immutable SQL
administrator login requires operator-managed replacement; pipelines never convert or delete servers.
For ordinary redeployments, pass `sqlCreateServer=false`: creation-only administrator and authentication
properties are omitted while tags, public network access, firewall IP ranges and databases remain managed.
The module-level equivalent is `createServer=false`. Manual deployments must select this explicitly;
the GitHub Actions helper selects it through read-only lookups and rejects mismatched authentication.
New servers default to `sqlCreateServer=true`. Repeated same-mode deployments must preserve data.

For `SqlAuth`, configure `SQL_ADMIN_USER`, `SQL_ADMIN_PASSWORD`, `SQL_MIGRATION_USER`, and
`SQL_MIGRATION_PASSWORD` environment secrets before deployment. The workflows pass the administrator
username/password to creation and automatically provision contained users after IaC and before migrations.
The administrator is used only for provisioning; migrations use the separate migration credential.
Runtime credentials are generated and retained in the API App Service connection string, not additional
GitHub secrets. The helper never changes server authentication or removes existing data.
Entra-only examples and managed-identity bootstrap remain the default.

The deployment owner chooses an existing administrator group in the workload tenant.
Censic may select its internal operations group; customer installations select a customer-owned
group, never an embedded publisher group. This contract requires an administrator group;
no-human-access installation is not implemented. Routine debugging should use separately
granted least-privilege database users/groups. The administrator retains broad data access,
independent of application tenant/owner authorization. Publisher support access is not automatic.

To override a top-level parameter for one run, add inline `name=value` pairs after the `.bicepparam` file. Inline values win over the file, and the file must be a `.bicepparam` (do not mix it with a JSON parameters file). This needs a recent Azure CLI and Bicep CLI.

```powershell
az deployment group create `
	--resource-group <your-resource-group> `
	--template-file bicep/templates/workload-usermachines.bicep `
	--parameters bicep/variables/workload-usermachines-standalone-dev.bicepparam `
	--parameters adminUsername=<user> adminPassword=$env:VM_ADMIN_PASSWORD
```

Inline overrides replace a whole top-level parameter. Object parameters such as `sql` cannot have one property overridden (`sql.adminPassword=...` is not supported), so use the environment variable for secrets nested inside `sql`. Passing secrets as inline arguments can expose them in process listings and shell history; prefer the environment variable or a prompt.

---

## Repository Structure

- `bicep/modules/` — Atomic Bicep modules (atoms)
- `bicep/templates/` — Composite Bicep templates (organisms)
- `bicep/types/` — Shared user-defined types (modes, shared and VNet references)
- `bicep/variables/` — Environment-specific `.bicepparam` files for templates
- `scripts/` — PowerShell automation (see [Scripts](#scripts))
- `docs/` — Governance conventions and product deployment examples

---

## Azure AI Foundry (Shared)

This repository includes a shared Azure AI Foundry deployment path that avoids private networking and enterprise hub-and-spoke dependencies.

### New Assets

- Module: `bicep/modules/aif-foundry.bicep`
- Template: `bicep/templates/platform-shared-ai-foundry.bicep`
- Variables: `bicep/variables/platform-shared-ai-foundry-dev.bicepparam`

### Scope

- Deploys Azure AI Foundry hub (`Microsoft.CognitiveServices/accounts`, kind `AIServices`).
- Deploys Azure AI Foundry project resource.
- Deploys a configurable model deployment.
- Outputs endpoint and deployment identifiers for provider integration.

### Validate

```sh
az deployment group what-if \
	--resource-group <your-resource-group> \
	--template-file bicep/templates/platform-shared-ai-foundry.bicep \
	--parameters bicep/variables/platform-shared-ai-foundry-dev.bicepparam
```

### Deploy

```sh
az deployment group create \
	--resource-group <your-resource-group> \
	--template-file bicep/templates/platform-shared-ai-foundry.bicep \
	--parameters bicep/variables/platform-shared-ai-foundry-dev.bicepparam
```

### Provider Configuration Example

Use deployment outputs with your provider abstraction:

```json
{
	"AgentProvider": {
		"Provider": "Foundry",
		"Endpoint": "<foundry-endpoint>",
		"Deployment": "default"
	}
}
```

### Local vs Cloud Provider Selection

- Local/self-hosted option: Ollama
- Managed cloud option: Azure AI Foundry
- Existing managed option: Azure OpenAI

Switching providers should remain configuration-driven through your `AgentProviderOptions` pattern.

---

## Azure AI Foundry (Spoke)

The spoke Foundry deployment creates an independent Foundry hub and project with public access disabled, network ACLs set to deny by default, local authentication disabled, and a private endpoint connected to a subnet in the target spoke.

### New Assets

- Template: `bicep/templates/platform-spoke-ai-foundry.bicep`
- Variables: `bicep/variables/platform-spoke-ai-foundry-dev.bicepparam`

### Required Network Inputs

- A private-endpoint subnet in the target spoke VNet
- A Private DNS zone for `privatelink.cognitiveservices.azure.com`
- DNS zone linking from the clients' VNets to the private DNS zone
- RBAC assignments for the calling managed identities or security principals

The private endpoint and Foundry hub may be deployed in different resource groups and, where supported by the Azure resource relationship, different subscriptions. The deployment identity must have permission to create the Foundry resources and the private endpoint. The DNS zone resource ID must point to the zone used by the spoke's DNS architecture.

### Validate

```sh
az deployment group what-if \
	--resource-group <spoke-resource-group> \
	--template-file bicep/templates/platform-spoke-ai-foundry.bicep \
	--parameters bicep/variables/platform-spoke-ai-foundry-dev.bicepparam
```

### Deploy

```sh
az deployment group create \
	--resource-group <spoke-resource-group> \
	--template-file bicep/templates/platform-spoke-ai-foundry.bicep \
	--parameters bicep/variables/platform-spoke-ai-foundry-dev.bicepparam
```

Deploy the same template independently for development/test, production, subsidiary, or large-product spokes by supplying a parameter file with that spoke's subscription, resource group, subnet, DNS zone, model capacity, and naming values.

---

## Azure Ollama (Shared)

This repository includes a shared Ollama deployment path using Azure Container Apps with persistent model storage and no VNet/SNet onboarding.

### New Assets

- Module: `bicep/modules/ca-ollama.bicep`
- Template: `bicep/templates/platform-shared-ai-ollama.bicep`
- Variables: `bicep/variables/platform-shared-ai-ollama-dev.bicepparam`

### Scope

- Deploys Azure Container Apps managed environment.
- Deploys Azure Container App running `ollama/ollama`.
- Configures optional public ingress; networking is not attached to a hub or spoke.
- Pulls configured model at startup.
- Persists downloaded models to Azure Files mounted into the container.

### Validate

```sh
az deployment group what-if \
	--resource-group <your-resource-group> \
	--template-file bicep/templates/platform-shared-ai-ollama.bicep \
	--parameters bicep/variables/platform-shared-ai-ollama-dev.bicepparam
```

### Deploy

```sh
az deployment group create \
	--resource-group <your-resource-group> \
	--template-file bicep/templates/platform-shared-ai-ollama.bicep \
	--parameters bicep/variables/platform-shared-ai-ollama-dev.bicepparam
```

### Provider Configuration Mapping

Azure-hosted Ollama:

```json
{
	"AgentProvider": {
		"Provider": "Ollama",
		"Endpoint": "http://<ollama-internal-fqdn>",
		"Model": "phi4"
	}
}
```

Local development:

```json
{
	"AgentProvider": {
		"Provider": "Ollama",
		"Endpoint": "http://localhost:11434",
		"Model": "phi4"
	}
}
```

Both use the same provider shape and differ only by environment-specific configuration values.

---

## Contributing

Contributions are welcome! Please ensure new modules and templates follow the atomic design principles and include documentation and sample parameters.

---

## License

This project is licensed under the MIT License. See the [LICENSE](LICENSE) file for details.
