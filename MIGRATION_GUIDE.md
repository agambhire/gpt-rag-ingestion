# Migration Guide: App Configuration → Environment Variables

This guide helps you migrate from Azure App Configuration to environment variables to resolve SSL certificate issues.

## 🎯 Why Migrate?

**Benefits of the new environment-first approach:**
- ✅ Resolves SSL certificate connection issues with App Configuration
- ✅ Faster startup (no network calls during initialization)
- ✅ Simpler local development setup
- ✅ Better security (secrets stored locally, not fetched over network)
- ✅ Works in air-gapped environments
- ✅ Backward compatible with existing App Configuration setups

## 🔄 Migration Steps

### Step 1: Extract Your Current Configuration

If you currently use App Configuration, extract your values:

```bash
# List all configuration values (replace with your details)
az appconfig kv list --name "appcs-your-token" --label "gpt-rag" --auth-mode login
```

### Step 2: Create Environment Variables File

1. **Copy the template:**
   ```bash
   cp .env.template .env
   ```

2. **Fill in your values** (use the output from Step 1):
   ```bash
   # Edit .env with your actual values
   AI_FOUNDRY_ACCOUNT_ENDPOINT="https://your-ai-foundry.openai.azure.com/"
   CHAT_DEPLOYMENT_NAME="gpt-4o"
   EMBEDDING_DEPLOYMENT_NAME="text-embedding-3-large"
   # ... etc
   ```

### Step 3: Update Your Deployment

Choose one of the deployment options:

#### Option A: Environment Variables Only (Recommended)

1. **Remove or comment out APP_CONFIG_ENDPOINT:**
   ```bash
   # export APP_CONFIG_ENDPOINT=""  # Comment out or remove
   ```

2. **Set your environment variables:**
   ```bash
   # Linux/macOS
   export $(cat .env | xargs)
   
   # Windows PowerShell
   Get-Content .env | ForEach-Object { 
       if ($_ -match '^([^=]+)=(.*)$') { 
           [Environment]::SetEnvironmentVariable($matches[1], $matches[2])
       }
   }
   ```

#### Option B: Hybrid Approach (App Config + Environment Fallback)

Keep your App Configuration but let environment variables take precedence:

```bash
# Set APP_CONFIG_ENDPOINT for fallback
export APP_CONFIG_ENDPOINT="https://appcs-your-token.azconfig.io"

# Set critical environment variables to override App Config
export AI_FOUNDRY_ACCOUNT_ENDPOINT="https://your-ai-foundry.openai.azure.com/"
export INGESTION_APP_APIKEY="your-secure-api-key"
```

### Step 4: Test the Migration

1. **Run the application:**
   ```bash
   python -m uvicorn main:app --host 0.0.0.0 --port 80 --reload
   ```

2. **Check the logs for confirmation:**
   ```
   ✅ Successfully connected to Azure App Configuration  # If using hybrid
   🔧 Setting up environment-only configuration client   # If using env-only
   ```

3. **Test an ingestion endpoint:**
   ```bash
   curl -X POST "http://localhost:80/api/documents/upload" \
        -H "X-API-KEY: your-secure-api-key" \
        -H "Content-Type: application/json" \
        -d '{"test": "data"}'
   ```

## 🔍 Troubleshooting

### Common Issues & Solutions

**❌ SSL Certificate Errors**
```
ssl.SSLError: [SSL: CERTIFICATE_VERIFY_FAILED]
```
**✅ Solution:** Use environment variables only (set `APP_CONFIG_ENDPOINT=""`)

---

**❌ Missing Environment Variables**
```
The environment variable 'AI_FOUNDRY_ACCOUNT_ENDPOINT' is not set.
```
**✅ Solution:** Check your `.env` file and ensure variables are loaded:
```bash
# Verify variable is set
echo $AI_FOUNDRY_ACCOUNT_ENDPOINT

# Load .env file if needed
export $(cat .env | xargs)
```

---

**❌ Deployment Script Errors**
```
Missing or invalid configuration values: CONTAINER_REGISTRY_NAME
```
**✅ Solution:** Ensure deployment variables are set:
```bash
export CONTAINER_REGISTRY_NAME="your-acr-name"
export AZURE_RESOURCE_GROUP="your-resource-group"
export AZURE_SUBSCRIPTION_ID="your-subscription-id"
```

---

**❌ Docker Issues**
```
Environment variables not found in container
```
**✅ Solution:** Pass environment file to Docker:
```bash
docker run -p 80:80 --env-file .env gpt-rag-ingestion
```

## 📋 Environment Variables Checklist

### ✅ Required Variables
- [ ] `AI_FOUNDRY_ACCOUNT_ENDPOINT`
- [ ] `CHAT_DEPLOYMENT_NAME` 
- [ ] `EMBEDDING_DEPLOYMENT_NAME`
- [ ] `STORAGE_ACCOUNT_NAME`
- [ ] `SEARCH_SERVICE_NAME`
- [ ] `AI_SEARCH_INDEX_NAME`
- [ ] `INGESTION_APP_APIKEY`
- [ ] `AZURE_TENANT_ID`
- [ ] `AZURE_CLIENT_ID`

### ✅ Optional Variables (with defaults)
- [ ] `OPENAI_API_VERSION` (default: "2024-10-21")
- [ ] `DOCUMENTS_STORAGE_CONTAINER` (default: "documents")
- [ ] `INDEXER_MAX_CONCURRENCY` (default: "8")
- [ ] `CHUNKING_NUM_TOKENS` (default: "2048")
- [ ] `TOKEN_OVERLAP` (default: "100")

### ✅ Deployment Variables (if using deployment scripts)
- [ ] `CONTAINER_REGISTRY_NAME`
- [ ] `AZURE_RESOURCE_GROUP`
- [ ] `AZURE_SUBSCRIPTION_ID`

## 🚀 Next Steps

After successful migration:

1. **Remove App Configuration dependency** (optional):
   - Comment out `APP_CONFIG_ENDPOINT` in all configurations
   - Remove App Configuration from your Azure resources if no longer needed

2. **Secure your environment variables:**
   - Add `.env` to `.gitignore` (already included)
   - Use Azure Key Vault for production secrets
   - Consider Azure Container Apps environment variables for cloud deployments

3. **Update your team:**
   - Share the `.env.template` file
   - Update deployment documentation
   - Train team members on the new configuration approach

## 📞 Need Help?

- **Check logs** for detailed error messages
- **Review `.env.template`** for complete variable descriptions
- **Test locally first** before deploying to production
- **Keep App Configuration as fallback** during transition period

The refactored application is fully backward compatible, so you can migrate gradually and keep App Configuration as a safety net.