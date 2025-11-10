# Migration Guide: Environment Variables to Key Vault + Managed Identity

This guide helps you migrate from your current environment variable configuration to the new **Azure Key Vault + Managed Identity** approach for enhanced security and scalability.

## 🎯 Migration Overview

**What's Changing:**
- ✅ Environment variables remain for non-sensitive configuration
- ✅ Secrets move to Azure Key Vault for enhanced security  
- ✅ Managed Identity replaces connection strings
- ✅ Hierarchical configuration: Environment Variables → Key Vault → App Configuration → Defaults

**What Stays The Same:**
- ✅ Your current environment variables continue to work
- ✅ No breaking changes to application code
- ✅ Backward compatibility maintained

## 📋 Pre-Migration Checklist

### 1. Verify Prerequisites
```bash
# Check Azure CLI login
az account show

# Verify you have required permissions
az role assignment list --assignee $(az account show --query user.name -o tsv) --scope $(az group show --name your-resource-group --query id -o tsv)
```

### 2. Backup Current Configuration
```bash
# Export current environment variables
env | grep -E "(AI_FOUNDRY|SEARCH|STORAGE|DOC_INTELLIGENCE)" > backup-env-vars.txt

# Backup azd environment 
azd env get-values > backup-azd-env.txt
```

## 🚀 Step-by-Step Migration

### Step 1: Deploy Enhanced Infrastructure

Deploy the new infrastructure with Key Vault support:

```bash
# Option A: Use enhanced Bicep template
cp infra/main-enhanced.bicep infra/main.bicep

# Option B: Add to existing infrastructure
# Review infra/main-enhanced.bicep and merge Key Vault resources into your existing template

# Deploy with Key Vault enabled
azd provision --parameter enableKeyVault=true
```

### Step 2: Configure Key Vault Secrets

Store sensitive configuration in Key Vault:

```bash
# Get Key Vault name from deployment
KEY_VAULT_NAME=$(azd env get-values | grep KEY_VAULT_NAME | cut -d'=' -f2)

# Store secrets (replace with your actual values)
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "ai-foundry-api-key" --value "your-ai-foundry-api-key"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "ai-foundry-endpoint" --value "https://your-ai-foundry.openai.azure.com/"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "search-service-key" --value "your-search-service-key"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "search-service-endpoint" --value "https://your-search.search.windows.net"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "storage-connection-string" --value "your-storage-connection-string"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "doc-intelligence-key" --value "your-doc-intelligence-key"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "doc-intelligence-endpoint" --value "https://your-doc-intelligence.cognitiveservices.azure.com/"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "ingestion-app-apikey" --value "$(openssl rand -hex 32)"
```

### Step 3: Update Environment Configuration

Set Key Vault URL in your environment:

```bash
# Set Key Vault URL
KEY_VAULT_URL=$(azd env get-values | grep AZURE_KEY_VAULT_URL | cut -d'=' -f2)
azd env set AZURE_KEY_VAULT_URL $KEY_VAULT_URL

# Get Managed Identity Client ID
AZURE_CLIENT_ID=$(azd env get-values | grep AZURE_CLIENT_ID | cut -d'=' -f2)
azd env set AZURE_CLIENT_ID $AZURE_CLIENT_ID

# Optional: Keep App Configuration for non-sensitive settings
# azd env set APP_CONFIG_ENDPOINT "https://your-app-config.azconfig.io"
```

### Step 4: Deploy with Key Vault Support

Deploy the application with enhanced configuration:

```bash
# Deploy with Key Vault integration
./scripts/deploy.ps1 -UseKeyVault

# OR for bash
./scripts/deploy.sh --use-keyvault
```

### Step 5: Verify Migration

Test that the application works with the new configuration:

```bash
# Check application logs
az containerapp logs show --name your-data-ingest-app --resource-group your-resource-group

# Test configuration loading locally
python -c "
from tools.appconfig import AppConfigClient
import os
os.environ['AZURE_KEY_VAULT_URL'] = 'https://your-keyvault.vault.azure.net/'
client = AppConfigClient()
print('✅ Configuration client initialized successfully')
"
```

## 🔄 Configuration Priority Verification

Test the hierarchical configuration loading:

```bash
# Test 1: Environment variable override (highest priority)
export AI_FOUNDRY_ACCOUNT_ENDPOINT="override-from-env"
python -c "from tools.appconfig import AppConfigClient; print(AppConfigClient().get('AI_FOUNDRY_ACCOUNT_ENDPOINT'))"
# Should output: override-from-env

# Test 2: Key Vault fallback
unset AI_FOUNDRY_ACCOUNT_ENDPOINT  
python -c "from tools.appconfig import AppConfigClient; print(AppConfigClient().get('AI_FOUNDRY_ACCOUNT_ENDPOINT'))"
# Should output: value from Key Vault

# Test 3: Non-sensitive config from environment
export CHAT_DEPLOYMENT_NAME="gpt-4o"
python -c "from tools.appconfig import AppConfigClient; print(AppConfigClient().get('CHAT_DEPLOYMENT_NAME'))"
# Should output: gpt-4o
```

## 📊 Migration Validation

### Security Verification
```bash
# 1. Verify Managed Identity has Key Vault access
az keyvault secret list --vault-name $KEY_VAULT_NAME

# 2. Check no secrets in environment variables
azd env get-values | grep -i "key\|secret\|password" || echo "✅ No secrets in environment"

# 3. Verify RBAC permissions
az role assignment list --scope $(az keyvault show --name $KEY_VAULT_NAME --query id -o tsv)
```

### Performance Testing
```bash
# Test configuration loading speed
python -c "
import time
from tools.appconfig import AppConfigClient

start = time.time()
client = AppConfigClient()
for i in range(10):
    client.get('AI_FOUNDRY_ACCOUNT_ENDPOINT')
end = time.time()

print(f'✅ 10 config lookups completed in {end-start:.3f} seconds')
"
```

## 🔧 Troubleshooting

### Common Issues and Solutions

#### "KeyVault Secret Not Found"
```bash
# Check secret exists
az keyvault secret list --vault-name $KEY_VAULT_NAME --query "[].name" -o table

# Verify naming patterns (try different formats)
az keyvault secret show --vault-name $KEY_VAULT_NAME --name "ai-foundry-api-key"
az keyvault secret show --vault-name $KEY_VAULT_NAME --name "AI_FOUNDRY_API_KEY"  
```

#### "Access Denied to Key Vault"
```bash
# Check Managed Identity permissions
az role assignment list --scope $(az keyvault show --name $KEY_VAULT_NAME --query id -o tsv)

# Verify Container App is using correct identity
az containerapp show --name your-data-ingest-app --resource-group your-resource-group --query "identity"
```

#### "Configuration Client Initialization Failed"
```bash
# Verify environment variables are set
echo "Key Vault URL: $AZURE_KEY_VAULT_URL"
echo "Client ID: $AZURE_CLIENT_ID"

# Test Azure CLI authentication
az account show
```

## 📈 Post-Migration Benefits

After successful migration you'll have:

✅ **Enhanced Security**: Secrets stored in Azure Key Vault, not environment variables  
✅ **Managed Identity**: No connection strings or service principal secrets  
✅ **Configuration Hierarchy**: Environment variables for overrides, Key Vault for secrets  
✅ **Audit Trail**: Key Vault access logs and monitoring  
✅ **Secret Rotation**: Automated secret rotation capabilities  
✅ **Scalability**: Centralized secret management across environments

## 🔄 Rollback Plan

If you need to rollback:

1. **Remove Key Vault environment variables**:
   ```bash
   azd env unset AZURE_KEY_VAULT_URL
   ```

2. **Restore original environment variables**:
   ```bash
   # From your backup
   source backup-env-vars.txt
   ```

3. **Redeploy without Key Vault**:
   ```bash
   ./scripts/deploy.ps1  # Without -UseKeyVault flag
   ```

## 🎉 Next Steps

Consider these advanced features:

- **Secret Rotation**: Set up automatic secret rotation in Key Vault
- **Private Endpoints**: Enhance security with Key Vault private endpoints  
- **Multi-Environment**: Use Key Vault references in App Configuration
- **Monitoring**: Set up Azure Monitor alerts for Key Vault access
- **Compliance**: Enable Key Vault audit logs for compliance requirements

---

**Need Help?** Check the logs in Azure Container Apps or run the validation scripts above. The configuration client provides detailed logging about where each value is loaded from.