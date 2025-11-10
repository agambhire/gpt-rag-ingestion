# ⚡ Quick Deployment Steps

## 🎯 **Prerequisites (5 minutes)**
```powershell
# Verify tools
az --version          # Azure CLI
azd version           # Azure Developer CLI  
docker --version      # Docker Desktop

# Login and check permissions
az account show
az role assignment list --assignee $(az account show --query user.name -o tsv)
```

## 🚀 **Deploy Infrastructure (10 minutes)**
```powershell
# Set your project parameters
$WORKLOAD_NAME = "gptrag"
$ENVIRONMENT_NAME = "dev"

# Deploy with Key Vault enabled
azd init
azd env set workloadName $WORKLOAD_NAME
azd env set environmentName $ENVIRONMENT_NAME  
azd env set enableKeyVault true
azd provision
```

## 🔐 **Store Secrets (5 minutes)**
```powershell
# Get Key Vault name
$KEY_VAULT_NAME = $(azd env get-values | grep KEY_VAULT_NAME | Cut -d'=' -f2)

# Store your secrets (replace with actual values)
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "ai-foundry-api-key" --value "your-actual-api-key"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "ai-foundry-endpoint" --value "https://your-ai-foundry.openai.azure.com/"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "search-service-key" --value "your-search-key"
az keyvault secret set --vault-name $KEY_VAULT_NAME --name "search-service-endpoint" --value "https://your-search.search.windows.net"
```

## 🐳 **Deploy Application (3 minutes)**
```powershell
# Deploy with Key Vault support
./scripts/deploy.ps1 -UseKeyVault
```

## ✅ **Test Deployment (2 minutes)**
```powershell
# Test configuration client
python -c "
from tools.appconfig import AppConfigClient
import os
os.environ['AZURE_KEY_VAULT_URL'] = '$(azd env get-values | grep AZURE_KEY_VAULT_URL | Cut -d'=' -f2)'
client = AppConfigClient()
print('✅ Configuration client working!')
print('🧪 Test value:', client.get('TEST_KEY', 'default'))
"

# Get app URL and test
$APP_NAME = $(azd env get-values | grep DATA_INGEST_APP_NAME | Cut -d'=' -f2)
$RESOURCE_GROUP = $(azd env get-values | grep AZURE_RESOURCE_GROUP | Cut -d'=' -f2)
$APP_URL = az containerapp show --name $APP_NAME --resource-group $RESOURCE_GROUP --query "properties.configuration.ingress.fqdn" -o tsv
echo "🌐 App URL: https://$APP_URL"
```

## 🎉 **You're Done!**
- ✅ Infrastructure deployed with Key Vault
- ✅ Secrets securely stored  
- ✅ Application running with Managed Identity
- ✅ SSL certificate issues resolved
- ✅ Production-ready configuration management

**Total Time: ~25 minutes**

---

**Next Steps:**
- See [DEPLOYMENT_GUIDE.md](./DEPLOYMENT_GUIDE.md) for detailed instructions
- Check [KEY_VAULT_MIGRATION_GUIDE.md](./KEY_VAULT_MIGRATION_GUIDE.md) for migration from existing setup