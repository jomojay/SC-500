using 'main.bicep'

// No secrets in this file. Object IDs are identifiers, not credentials.
param nameSuffix = 'IaC'

// Optional: principal ID of a user-assigned managed identity (for example one you create on Day 10 or 13).
// Leave empty to skip the federated credential.
param workerManagedIdentityPrincipalId = ''
