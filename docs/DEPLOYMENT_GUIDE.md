# 🚀 Azure Key Vault + Managed Identity Deployment Guide

This guide provides step-by-step instructions for deploying your enhanced GPT-RAG data ingestion application with Azure Key Vault and Managed Identity support.

## 🎯 **Deployment Overview**

Your deployment includes:
- ✅ Azure Key Vault for secure secret storage
- ✅ Managed Identity for authentication
- ✅ Container Apps with enhanced configuration
- ✅ Container Registry with RBAC permissions
- ✅ App Configuration (optional)

## 📋 **Prerequisites**

### 1. Verify Tools and Access
```powershell
# Check Azure CLI version (requires 2.50.0+)
az --version

# Verify Azure Developer CLI
azd version

# Check Docker Desktop
docker --version

# Verify you're logged in to Azure
az account show

# Check your subscription permissions
az role assignment list --assignee $(az account show --query user.name -o tsv) --include-inherited
```

### 2. Prepare Environment Variables
```powershell
# Set your project parameters
$WORKLOAD_NAME = "gptrag"          # Up to 10 characters
$ENVIRONMENT_NAME = "dev"          # e.g., dev, test, prod
$LOCATION = "East US"              # Azure region

# Optional: Set resource group (if different from azd default)
$RESOURCE_GROUP = "rg-$WORKLOAD_NAME-$ENVIRONMENT_NAME"
```

## 🏗️ **Step 1: Deploy Infrastructure**

### Option A: Using Azure Developer CLI (Recommended)
```powershell
# Initialize azd environment (if not already done)
azd init

# Set environment variables for deployment
azd env set workloadName $WORKLOAD_NAME
azd env set environmentName $ENVIRONMENT_NAME
azd env set location $LOCATION
azd env set enableKeyVault true
azd env set enableAppConfiguration true

# Deploy infrastructure with Key Vault
azd provision
```

### Option B: Using Bicep Directly
```powershell
# Create resource group
az group create --name $RESOURCE_GROUP --location $LOCATION

# Deploy enhanced Bicep template
az deployment group create `
  --resource-group $RESOURCE_GROUP `
  --template-file "infra/main-enhanced.bicep" `
  --parameters workloadName=$WORKLOAD_NAME `
  --parameters environmentName=$ENVIRONMENT_NAME `
  --parameters enableKeyVault=true `
  --parameters enableAppConfiguration=true `
  --parameters location=$LOCATION
```

### Verify Infrastructure Deployment
```powershell
# Check deployment status
azd env get-values

# Verify Key Vault was created
$KEY_VAULT_NAME = $(azd env get-values | grep KEY_VAULT_NAME | Cut -d'=' -f2)
az keyvault show --name $KEY_VAULT_NAME

# Verify Managed Identity
$MANAGED_IDENTITY_ID = $(azd env get-values | grep AZURE_CLIENT_ID | Cut -d'=' -f2)
echo "Managed Identity Client ID: $MANAGED_IDENTITY_ID"
```

## 🔐 **Step 2: Configure Secrets in Key Vault**

### Store API Keys and Connection Strings
```powershell
# Get Key Vault name from deployment
$KEY_VAULT_NAME = $(azd env get-values | grep KEY_VAULT_NAME | Cut -d'=' -f2)

# Store AI Foundry/Azure OpenAI secrets
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "ai-foundry-api-key" --value "your-ai-foundry-api-key"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "ai-foundry-endpoint" --value "https://your-ai-foundry.openai.azure.com/"

# Store Azure AI Search secrets
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "search-service-key" --value "your-search-service-key"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "search-service-endpoint" --value "https://your-search.search.windows.net"

# Store Azure Storage connection string
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "storage-connection-string" --value "your-storage-connection-string"

# Store Document Intelligence secrets
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "doc-intelligence-key" --value "your-doc-intelligence-key"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "doc-intelligence-endpoint" --value "https://your-doc-intelligence.cognitiveservices.azure.com/"

# Generate and store ingestion API key
$INGESTION_API_KEY = [System.Web.Security.Membership]::GeneratePassword(32, 8)
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "ingestion-app-apikey" --value $INGESTION_API_KEY

echo "✅ Secrets stored in Key Vault: $KEY_VAULT_NAME"
```

### Verify Secret Storage
```powershell
# List all secrets (names only)
az keyvault secret list --vault-name $KEY_VAULT_NAME --query "[].name" -o table

# Test secret retrieval
az keyvault secret show --vault-name $KEY_VAULT_NAME --name "ai-foundry-api-key" --query "value" -o tsv
```

## 🐳 **Step 3: Build and Deploy Application**

### Enhanced Deployment with Key Vault Support
```powershell
# Deploy application with Key Vault integration
./scripts/deploy.ps1 -UseKeyVault

# Alternative: If you prefer bash
# ./scripts/deploy.sh --use-keyvault
```

### Manual Container Build (if needed)
```powershell
# Get container registry details
$CONTAINER_REGISTRY = $(azd env get-values | grep CONTAINER_REGISTRY_LOGIN_SERVER | Cut -d'=' -f2)
$REGISTRY_NAME = $(azd env get-values | grep CONTAINER_REGISTRY_NAME | Cut -d'=' -f2)

# Login to Azure Container Registry
az acr login --name $REGISTRY_NAME

# Build and tag image
$IMAGE_TAG = "$(git rev-parse --short HEAD)"
docker build -t "${CONTAINER_REGISTRY}/gpt-rag-data-ingestion:${IMAGE_TAG}" .

# Push image
docker push "${CONTAINER_REGISTRY}/gpt-rag-data-ingestion:${IMAGE_TAG}"

# Update Container App
$APP_NAME = $(azd env get-values | grep DATA_INGEST_APP_NAME | Cut -d'=' -f2)
$RESOURCE_GROUP = $(azd env get-values | grep AZURE_RESOURCE_GROUP | Cut -d'=' -f2)

az containerapp update `
  --name $APP_NAME `
  --resource-group $RESOURCE_GROUP `
  --image "${CONTAINER_REGISTRY}/gpt-rag-data-ingestion:${IMAGE_TAG}"
```

## ⚙️ **Step 4: Configure Environment Variables**

### Set Non-Sensitive Configuration
```powershell
# Set application configuration in Container Apps
$APP_NAME = $(azd env get-values | grep DATA_INGEST_APP_NAME | Cut -d'=' -f2)
$RESOURCE_GROUP = $(azd env get-values | grep AZURE_RESOURCE_GROUP | Cut -d'=' -f2)

# Update environment variables
az containerapp update `
  --name $APP_NAME `
  --resource-group $RESOURCE_GROUP `
  --set-env-vars `
  CHAT_DEPLOYMENT_NAME="gpt-4o" `
  EMBEDDING_DEPLOYMENT_NAME="text-embedding-ada-002" `
  CHUNKING_NUM_TOKENS="2048" `
  CHUNKING_OVERLAP_PERCENTAGE="10" `
  PROCESSING_LANGUAGE="en" `
  ENABLE_TRANSCRIPTION="false" `
  ENABLE_SHAREPOINT_MONITORING="false" `
  LOG_LEVEL="INFO" `
  ENABLE_TELEMETRY="true"
```

### Verify Container Apps Configuration
```powershell
# Check Container App status
az containerapp show --name $APP_NAME --resource-group $RESOURCE_GROUP --query "properties.configuration"

# View environment variables
az containerapp show --name $APP_NAME --resource-group $RESOURCE_GROUP --query "properties.template.containers[0].env" -o table
```

## 🧪 **Step 5: Test and Validate Deployment**

### Test Configuration Loading
```powershell
# Test the enhanced configuration client locally
python -c "
from tools.appconfig import AppConfigClient
import os

# Set Key Vault URL from deployment
os.environ['AZURE_KEY_VAULT_URL'] = '$(azd env get-values | grep AZURE_KEY_VAULT_URL | Cut -d'=' -f2)'

# Test configuration client
client = AppConfigClient()
print('✅ Enhanced AppConfigClient initialized successfully')

# Test environment variable (highest priority)
os.environ['TEST_CONFIG'] = 'from-environment'
print('🧪 Test config from env:', client.get('TEST_CONFIG'))

# Test default fallback
print('🧪 Test default fallback:', client.get('NON_EXISTENT_KEY', 'default-value'))
"
```

### Test Application Endpoint
```powershell
# Get Container App URL
$APP_URL = az containerapp show --name $APP_NAME --resource-group $RESOURCE_GROUP --query "properties.configuration.ingress.fqdn" -o tsv

# Test health endpoint
curl "https://$APP_URL/health" -H "accept: application/json"

# Test API endpoint (if applicable)
curl "https://$APP_URL/api/status" -H "accept: application/json"
```

### Monitor Application Logs
```powershell
# View Container App logs
az containerapp logs show --name $APP_NAME --resource-group $RESOURCE_GROUP --follow

# Check for configuration loading messages
az containerapp logs show --name $APP_NAME --resource-group $RESOURCE_GROUP --query "[?contains(message, 'Config')]"
```

## 📊 **Step 6: Verify Security and Permissions**

### Test Managed Identity Access
```powershell
# Verify Key Vault access
az keyvault secret list --vault-name $KEY_VAULT_NAME

# Check role assignments
az role assignment list --scope $(az keyvault show --name $KEY_VAULT_NAME --query id -o tsv)

# Verify Container Registry access
az role assignment list --scope $(az acr show --name $REGISTRY_NAME --query id -o tsv)
```

### Security Validation
```powershell
# Check that no secrets are in environment variables
azd env get-values | Select-String -Pattern "(key|secret|password)" -CaseSensitive:$false

# Verify RBAC configuration
az role assignment list --assignee $MANAGED_IDENTITY_ID
```

## 🎯 **Step 7: Production Readiness Checklist**

### Performance and Monitoring
- [ ] **Application Insights** configured for telemetry
- [ ] **Log Analytics** workspace connected
- [ ] **Alerts** set up for Key Vault access anomalies
- [ ] **Health checks** configured and responding

### Security
- [ ] **Key Vault audit logs** enabled
- [ ] **RBAC permissions** verified (least privilege)
- [ ] **Network security** configured (if needed)
- [ ] **Secret rotation** schedule planned

### Reliability
- [ ] **Container App scaling** configured
- [ ] **Configuration caching** working (5-minute TTL)
- [ ] **Graceful fallback** tested (Key Vault unavailable)
- [ ] **Backup and disaster recovery** planned

## 🔄 **Step 8: Environment-Specific Deployments**

### Deploy to Additional Environments
```powershell
# Deploy to staging
azd env select staging
azd env set enableKeyVault true
azd provision
./scripts/deploy.ps1 -UseKeyVault

# Deploy to production
azd env select production
azd env set enableKeyVault true
azd provision
./scripts/deploy.ps1 -UseKeyVault
```

### Environment-Specific Configuration
```powershell
# Different Key Vaults per environment
# Dev: kv-gptrag-dev-xxxx
# Staging: kv-gptrag-staging-xxxx  
# Prod: kv-gptrag-prod-xxxx

# Environment-specific secrets
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "environment" --value $ENVIRONMENT_NAME
```

## 🚨 **Troubleshooting**

### Common Issues and Solutions

#### **"Key Vault access denied"**
```powershell
# Check Managed Identity permissions
az role assignment list --assignee $MANAGED_IDENTITY_ID

# Re-assign Key Vault Secrets User role if needed
az role assignment create --assignee $MANAGED_IDENTITY_ID --role "Key Vault Secrets User" --scope $(az keyvault show --name $KEY_VAULT_NAME --query id -o tsv)
```

#### **"Container App won't start"**
```powershell
# Check Container App logs
az containerapp logs show --name $APP_NAME --resource-group $RESOURCE_GROUP --tail 50

# Verify environment variables
az containerapp show --name $APP_NAME --resource-group $RESOURCE_GROUP --query "properties.template.containers[0].env"
```

#### **"Configuration client errors"**
```powershell
# Test locally with debug logging
$env:DEBUG = "true"
python -c "
from tools.appconfig import AppConfigClient
client = AppConfigClient()
print('Debug test completed')
"
```

### Support and Monitoring
```powershell
# Enable debug logging
azd env set LOG_LEVEL "DEBUG"

# Monitor Key Vault access
az monitor activity-log list --resource-group $RESOURCE_GROUP --start-time "2025-11-10T00:00:00Z"

# Check Container App health
az containerapp show --name $APP_NAME --resource-group $RESOURCE_GROUP --query "properties.runningStatus"
```

## 🎉 **Deployment Complete!**

Your Azure Key Vault + Managed Identity solution is now deployed and ready for production use. You have:

✅ **Secure secret management** with Azure Key Vault  
✅ **SSL certificate issues resolved** with environment-first configuration  
✅ **Enterprise-grade security** with Managed Identity  
✅ **Scalable configuration management** with hierarchical priority  
✅ **Production-ready monitoring** and logging  

Your GPT-RAG data ingestion application is now running with enterprise-level security and scalability! 🚀