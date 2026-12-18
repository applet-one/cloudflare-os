param appName string = 'cfos-workshop-poc'
param location string = resourceGroup().location
param environmentName string
param registryServer string
param pullIdentityName string
param image string
param storageAccountName string
param storageContainer string = 'workerd-state'
param statePrefix string = 'workshop-poc'
@description('Public IPv4 CIDR allowed to use the POC endpoint. Do not use 0.0.0.0/0.')
param testerCidr string
@secure()
@minLength(64)
param clusterKey string

resource environment 'Microsoft.App/managedEnvironments@2025-01-01' existing = { name: environmentName }
resource pullIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' existing = { name: pullIdentityName }
resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' existing = { name: storageAccountName }
var origin = 'https://${appName}.${environment.properties.defaultDomain}'

resource app 'Microsoft.App/containerApps@2025-01-01' = {
  name: appName
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: { '${pullIdentity.id}': {} }
  }
  properties: {
    environmentId: environment.id
    workloadProfileName: 'Consumption'
    configuration: {
      activeRevisionsMode: 'Single'
      registries: [{ server: registryServer, identity: pullIdentity.id }]
      secrets: [
        { name: 'cluster-key', value: clusterKey }
        { name: 'storage-key', value: storage.listKeys().keys[0].value }
      ]
      ingress: {
        external: true
        allowInsecure: false
        targetPort: 8080
        ipSecurityRestrictions: [{ name: 'poc-testers', action: 'Allow', ipAddressRange: testerCidr }]
      }
    }
    template: {
      scale: { minReplicas: 1, maxReplicas: 1 }
      containers: [{
        name: 'workerd'
        image: image
        args: ['--cluster-addr=127.0.0.1:0']
        env: [
          { name: 'PUBLIC_BASE_URL', value: origin }
          { name: 'WORKERD_CLUSTER_BUCKET', value: 'az://${storageContainer}/${statePrefix}' }
          { name: 'WORKERD_CLUSTER_KEY', secretRef: 'cluster-key' }
          { name: 'AZURE_STORAGE_ACCOUNT', value: storage.name }
          { name: 'AZURE_STORAGE_KEY', secretRef: 'storage-key' }
        ]
        resources: { cpu: json('1.0'), memory: '2Gi' }
        probes: [{ type: 'Readiness', httpGet: { path: '/api/version', port: 8080 } }]
      }]
    }
  }
}

output url string = 'https://${app.properties.configuration.ingress.fqdn}'
