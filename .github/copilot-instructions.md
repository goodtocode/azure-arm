# Copilot Instructions for azure-arm

## Agent Tooling and Languages
- Never assume Node.js or Python is installed. Do not require either for routine agent commands, scripts, tests, or validation; use existing supported tooling instead.
- Prefer PowerShell for scripting and automation, and C# for enterprise application code.
- Use an existing Node.js or Python dependency only when the task actually requires it and its availability has been verified; do not install either merely for agent convenience.

## Narrow Agent Operations
- Prefer built-in file, search, and edit tools and narrow, read-only operations; limit searches and reads to the relevant files and output.
- For shell commands, use simple, clearly scoped operations and repository-relative paths when the working directory is known and the tool permits them. Preserve the actual target and use absolute paths when required.
- Separate inspection from changes; run the smallest relevant validation first. Avoid unnecessary broad scans, chained commands, installs, and scripts with side effects.
- Never disguise an action, change its target, bypass a security control, or skip necessary validation to avoid approval. Request required approval for consequential or destructive operations.

## AI Data Handling

- Permit ordinary organization-owned code, Azure infrastructure, architecture, epics, and features in an approved development environment without a per-request override. These categories alone are not evidence of prohibited disclosure. Treat clearly synthetic placeholders and template identities as examples, not real personal data.
- Stop and request a redacted or synthetic example for secrets, credentials, tokens, private keys, payment card data, authentication data, or prohibited personal or regulated data. Do not reproduce sensitive values. Respect applicable customer, third-party, and intellectual-property restrictions.
- Warn and request clarification or sanitization only when there is a specific reason to believe material is restricted or unapproved. When safe and available, identify the category, applicable rule, and file or section without reproducing sensitive values; do not claim to know the cause of an opaque provider refusal.
- A separately approved Microsoft Foundry profile may allow additional organizational data classifications after review of the actual endpoint, model offering, deployment, processing and retention terms, access controls, and contractual requirements. A Foundry label alone does not establish approval or verify routing; never-send categories and other provider and tool boundaries still apply.

## Repository IaC Model

- This repository uses an atomic IaC design:
- `bicep/modules` are atoms (single-resource or tightly scoped reusable modules).
- `bicep/templates` are organisms (compositions of modules for a scenario/landing zone).
- `bicep/variables` contains `.bicepparam` files aligned to templates.

## Bicep Quality Baseline (Strongly Typed)

- Always use explicit parameter types (`string`, `int`, `bool`, `object`) and avoid untyped dynamic patterns.
- Prefer `@description(...)` on every parameter and output.
- Use bounded constraints wherever possible:
- `@allowed([...])` for enums and SKU/model options.
- `@minLength`, `@maxLength`, `@minValue` for guardrails.
- Use `@secure()` for secrets.
- Use explicit resource API versions in every resource declaration.
- Keep module output contracts explicit and typed (avoid broad object outputs unless necessary).

## Naming and Composition Conventions

- Keep names deterministic and parameterized from template-level inputs.
- Follow the existing composition style:
- template declares environment inputs.
- template calls one or more modules with mapped parameters.
- template surfaces key outputs required by downstream systems.
- Keep modules focused: one primary capability per module.

## Review Findings Applied

- Existing modules already use strong typing and constraints well; continue this pattern consistently for all new modules.
- Existing templates validate SKU and region values using `@allowed` and length attributes; new templates should do the same.
- Variables files are environment-specific and should stay lightweight, only setting template params and naming conventions.

## New Foundry Module Pattern

- New module: `bicep/modules/aif-foundry.bicep`
- New template: `bicep/templates/platform-shared-ai-foundry.bicep`
- New parameters: `bicep/variables/platform-shared-ai-foundry-dev.bicepparam`
- New spoke template: `bicep/templates/platform-spoke-ai-foundry.bicep`
- New spoke parameters: `bicep/variables/platform-spoke-ai-foundry-dev.bicepparam`
- Shared scope excludes private networking; spoke scope requires a private endpoint subnet and Private DNS zone.
- Spoke defaults disable public network access, deny network traffic by default, and disable local authentication.
- Reusable modules should default to portal-style public access; hub and spoke compositions must explicitly pass restrictive settings and required VNet/private endpoint inputs.
- Outputs are designed for provider wiring:
- `endpoint`
- `deploymentName`
- `projectName`
- `resourceId`

## Workload Template Pattern

- Workloads use one template per archetype: `bicep/templates/workload-<archetype>.bicep`. Current archetypes: `digitalproduct` (web, API, SQL, Function) and `usermachines` (VMs for people; not a digital product). Do not create per-component-combination templates.
- Slots: templates `workload-<archetype>[-zerotrust].bicep`; variables `workload-<archetype>-<mode>-<env>.bicepparam` (env: dev|test|stage|prod); platform variables `<template name>-<env|plat>.bicepparam`.
- Modes: 1 `standalone`, 2 `shared`, 3 `network`, 4 `zerotrust`. Each archetype declares which it supports (`digitalproduct`: all four; `usermachines`: standalone, network, zerotrust). Register new archetypes and modes in `$workloadArchetypes` and `$archetypeModes` in the validator.
- Mode is a typed parameter imported from `bicep/types/workload-types.bicep` (`digitalproduct`) or `bicep/types/usermachines-types.bicep`; private endpoints and hardening get a separate `workload-<archetype>-zerotrust.bicep`.
- Each archetype keeps its component contracts in `bicep/types/<archetype>-types.bicep`, shared by its standard and zero-trust templates so moving between modes only changes the variables file.
- Digital product components (web, api, sql, func) are optional typed object parameters; supplying the object deploys the component. User machines take a `machines` array.
- Reuse the atom for a resource; do not copy it. Compose (as `sent-` does with `work-`) or add a parameter with a public-by-default value.
- Secrets in variables files come from `readEnvironmentVariable(...)`, never literals.
- Run `pwsh scripts/validation/Test-IacConventions.ps1` after any template, types, or variables change. It must report no errors or warnings.

## Do / Do Not

- Do keep resource definitions public-access by default for shared scenarios unless explicitly asked otherwise.
- Do keep model/deployment settings configurable through parameters with safe defaults.
- Standalone templates install the complete product stack into one home resource group and do not consume separately managed App Insights, Key Vault, App Configuration, or network resources.
- Do not loosen existing typing/constraints for convenience.

## Deployment Workflow

- Do not check in JSON files generated by Bicep validation. Prefer `az bicep build --stdout --file <file>.bicep` for compile checks so no artifact is created; delete any accidentally generated JSON files before finalizing changes.
- Validate first:
- `az deployment group what-if --resource-group <rg> --template-file bicep/templates/<template>.bicep --parameters bicep/variables/<params>.bicepparam`
- Deploy:
- `az deployment group create --resource-group <rg> --template-file bicep/templates/<template>.bicep --parameters bicep/variables/<params>.bicepparam`
