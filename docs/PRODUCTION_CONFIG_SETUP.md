# Azure App Configuration with Key Vault References
# This approach stores sensitive data in Key Vault but references it through App Configuration

# 1. Store secrets in Key Vault
az keyvault secret set \
  --vault-name "your-keyvault" \
  --name "ingestion-api-key" \
  --value "your-secure-api-key"

az keyvault secret set \
  --vault-name "your-keyvault" \
  --name "ai-foundry-endpoint" \
  --value "https://your-ai-foundry.openai.azure.com/"

# 2. Create Key Vault references in App Configuration
az appconfig kv set \
  --name "your-app-config" \
  --key "INGESTION_APP_APIKEY" \
  --value '{"uri":"https://your-keyvault.vault.azure.net/secrets/ingestion-api-key"}' \
  --content-type "application/vnd.microsoft.appconfig.keyvaultref+json;charset=utf-8" \
  --label "gpt-rag"

az appconfig kv set \
  --name "your-app-config" \
  --key "AI_FOUNDRY_ACCOUNT_ENDPOINT" \
  --value '{"uri":"https://your-keyvault.vault.azure.net/secrets/ai-foundry-endpoint"}' \
  --content-type "application/vnd.microsoft.appconfig.keyvaultref+json;charset=utf-8" \
  --label "gpt-rag"

# 3. Store non-sensitive config directly in App Configuration
az appconfig kv set \
  --name "your-app-config" \
  --key "CHAT_DEPLOYMENT_NAME" \
  --value "gpt-4o" \
  --label "gpt-rag"

az appconfig kv set \
  --name "your-app-config" \
  --key "CHUNKING_NUM_TOKENS" \
  --value "2048" \
  --label "gpt-rag"