targetScope = 'resourceGroup'

@description('The location into which the resources should be deployed.')
param location string = resourceGroup().location

@description('The name of the workload that is being deployed. Up to 10 characters long.')
@minLength(2)
@maxLength(10)
param workloadName string

@description('The name of the environment (e.g. dev, test, prod, etc.). Up to 8 characters long.')
@minLength(2)
@maxLength(8)
param environmentName string

@description('A unique token to make resource names unique')
param resourceToken string = toLower(uniqueString(subscription().id, environmentName, location))

@description('Enable Key Vault for secure secret management')
param enableKeyVault bool = true

@description('Enable App Configuration for centralized configuration management')  
param enableAppConfiguration bool = true

@description('Tags to apply to all resources')
param tags object = {}

// Variables
var resourceName = '${workloadName}-${environmentName}-${resourceToken}'
var containerAppsEnvironmentName = 'cae-${resourceName}'
var containerRegistryName = replace('acr${resourceName}', '-', '')
var keyVaultName = 'kv-${resourceName}'
var appConfigurationName = 'appcs-${resourceName}'
var logAnalyticsName = 'log-${resourceName}'
var dataIngestAppName = 'ca-${resourceName}-data-ingest'
var managedIdentityName = 'id-${resourceName}'

// Managed Identity for Container Apps
resource managedIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: managedIdentityName
  location: location
  tags: tags
}

// Log Analytics Workspace
resource logAnalytics 'Microsoft.OperationalInsights/workspaces@2022-10-01' = {
  name: logAnalyticsName
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: 30
  }
}

// Container Apps Environment
resource containerAppsEnvironment 'Microsoft.App/managedEnvironments@2023-05-01' = {
  name: containerAppsEnvironmentName
  location: location
  tags: tags
  properties: {
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: {
        customerId: logAnalytics.properties.customerId
        sharedKey: logAnalytics.listKeys().primarySharedKey
      }
    }
  }
}

// Container Registry
resource containerRegistry 'Microsoft.ContainerRegistry/registries@2023-07-01' = {
  name: containerRegistryName
  location: location
  tags: tags
  sku: {
    name: 'Basic'
  }
  properties: {
    adminUserEnabled: true
  }
}

// Grant Managed Identity access to Container Registry
resource acrRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(containerRegistry.id, managedIdentity.id, 'AcrPull')
  scope: containerRegistry
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '7f951dda-4ed3-4680-a7ca-43fe172d538d') // AcrPull
    principalId: managedIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

// Key Vault (for secure secret management)
resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' = if (enableKeyVault) {
  name: keyVaultName
  location: location
  tags: tags
  properties: {
    enabledForDeployment: false
    enabledForTemplateDeployment: false
    enabledForDiskEncryption: false
    enableRbacAuthorization: true
    tenantId: tenant().tenantId
    sku: {
      family: 'A'
      name: 'standard'
    }
    networkAcls: {
      defaultAction: 'Allow'
      bypass: 'AzureServices'
    }
  }
}

// Grant Managed Identity Key Vault Secrets User role
resource keyVaultRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (enableKeyVault) {
  name: guid(keyVault.id, managedIdentity.id, 'KeyVaultSecretsUser')
  scope: keyVault
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '4633458b-17de-408a-b874-0445c86b69e6') // Key Vault Secrets User
    principalId: managedIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

// App Configuration (optional - for centralized non-sensitive settings)
resource appConfiguration 'Microsoft.AppConfiguration/configurationStores@2023-03-01' = if (enableAppConfiguration) {
  name: appConfigurationName
  location: location
  tags: tags
  sku: {
    name: 'free'
  }
  properties: {
    enablePurgeProtection: false
  }
}

// Grant Managed Identity App Configuration Data Reader role
resource appConfigRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (enableAppConfiguration) {
  name: guid(appConfiguration.id, managedIdentity.id, 'AppConfigurationDataReader')
  scope: appConfiguration
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '516239f1-63e1-4d78-a4de-a74fb236a071') // App Configuration Data Reader
    principalId: managedIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

// Data Ingestion Container App
resource dataIngestApp 'Microsoft.App/containerApps@2023-05-01' = {
  name: dataIngestAppName
  location: location
  tags: tags
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${managedIdentity.id}': {}
    }
  }
  properties: {
    managedEnvironmentId: containerAppsEnvironment.id
    configuration: {
      activeRevisionsMode: 'Single'
      ingress: {
        external: true
        targetPort: 8000
        allowInsecure: false
      }
      registries: [
        {
          server: containerRegistry.properties.loginServer
          identity: managedIdentity.id
        }
      ]
      secrets: [
        {
          name: 'registry-password'
          value: containerRegistry.listCredentials().passwords[0].value
        }
      ]
    }
    template: {
      containers: [
        {
          image: 'mcr.microsoft.com/azuredocs/containerapps-helloworld:latest'
          name: 'data-ingest'
          env: [
            {
              name: 'AZURE_CLIENT_ID'
              value: managedIdentity.properties.clientId
            }
            {
              name: 'AZURE_KEY_VAULT_URL'
              value: enableKeyVault ? 'https://${keyVaultName}.${environment().suffixes.keyvaultDns}/' : ''
            }
            {
              name: 'APP_CONFIG_ENDPOINT'
              value: enableAppConfiguration ? 'https://${appConfiguration.name}.azconfig.io' : ''
            }
            {
              name: 'CONTAINER_REGISTRY_LOGIN_SERVER'
              value: containerRegistry.properties.loginServer
            }
            {
              name: 'CONTAINER_REGISTRY_NAME'
              value: containerRegistry.name
            }
            {
              name: 'AZURE_RESOURCE_GROUP'
              value: resourceGroup().name
            }
            {
              name: 'DATA_INGEST_APP_NAME'
              value: dataIngestAppName
            }
          ]
          resources: {
            cpu: json('0.25')
            memory: '0.5Gi'
          }
        }
      ]
      scale: {
        minReplicas: 0
        maxReplicas: 10
      }
    }
  }
  dependsOn: [
    acrRoleAssignment
    keyVaultRoleAssignment
    appConfigRoleAssignment
  ]
}

// Outputs
output AZURE_KEY_VAULT_URL string = enableKeyVault ? 'https://${keyVaultName}.${environment().suffixes.keyvaultDns}/' : ''
output APP_CONFIG_ENDPOINT string = enableAppConfiguration ? 'https://${appConfigurationName}.azconfig.io' : ''
output AZURE_CLIENT_ID string = managedIdentity.properties.clientId
output CONTAINER_REGISTRY_LOGIN_SERVER string = containerRegistry.properties.loginServer
output CONTAINER_REGISTRY_NAME string = containerRegistry.name
output AZURE_RESOURCE_GROUP string = resourceGroup().name
output DATA_INGEST_APP_NAME string = dataIngestAppName
output AZURE_CONTAINER_APPS_ENVIRONMENT_ID string = containerAppsEnvironment.id

// Key Vault specific outputs (for setup scripts)
output KEY_VAULT_NAME string = enableKeyVault ? keyVault.name : ''
output MANAGED_IDENTITY_PRINCIPAL_ID string = managedIdentity.properties.principalId
