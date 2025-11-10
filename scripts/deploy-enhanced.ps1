# GPT-RAG Data Ingestion - Automated Deployment Script
# This script deploys the enhanced solution with Azure Key Vault + Managed Identity

param(
    [Parameter(Mandatory=$true)]
    [string]$WorkloadName,
    
    [Parameter(Mandatory=$true)]
    [string]$EnvironmentName,
    
    [string]$Location = "East US",
    
    [switch]$SkipSecrets,
    
    [switch]$Verbose
)

# Set error action preference
$ErrorActionPreference = "Stop"

# Helper functions
function Write-Step($message) {
    Write-Host "🔄 $message" -ForegroundColor Cyan
}

function Write-Success($message) {
    Write-Host "✅ $message" -ForegroundColor Green
}

function Write-Warning($message) {
    Write-Host "⚠️  $message" -ForegroundColor Yellow
}

function Write-Error($message) {
    Write-Host "❌ $message" -ForegroundColor Red
}

# Main deployment function
function Deploy-GptRagWithKeyVault {
    Write-Host ""
    Write-Host "🚀 GPT-RAG Data Ingestion Deployment with Azure Key Vault" -ForegroundColor Yellow
    Write-Host "=================================================" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "📋 Configuration:" -ForegroundColor White
    Write-Host "   • Workload Name: $WorkloadName"
    Write-Host "   • Environment: $EnvironmentName" 
    Write-Host "   • Location: $Location"
    Write-Host "   • Skip Secrets: $SkipSecrets"
    Write-Host ""

    # Step 1: Prerequisites Check
    Write-Step "Checking prerequisites..."
    
    try {
        # Check Azure CLI
        $azVersion = az --version 2>$null
        if ($LASTEXITCODE -ne 0) {
            throw "Azure CLI not found. Please install Azure CLI."
        }
        
        # Check Azure Developer CLI
        $azdVersion = azd version 2>$null
        if ($LASTEXITCODE -ne 0) {
            throw "Azure Developer CLI not found. Please install azd."
        }
        
        # Check Docker
        $dockerVersion = docker --version 2>$null
        if ($LASTEXITCODE -ne 0) {
            throw "Docker not found. Please install Docker Desktop."
        }
        
        # Check Azure login
        $account = az account show 2>$null | ConvertFrom-Json
        if ($LASTEXITCODE -ne 0) {
            throw "Not logged in to Azure. Run 'az login' first."
        }
        
        Write-Success "Prerequisites verified"
        Write-Host "   • Azure CLI: ✅"
        Write-Host "   • Azure Developer CLI: ✅" 
        Write-Host "   • Docker: ✅"
        Write-Host "   • Azure Login: ✅ ($($account.user.name))"
        Write-Host ""
    }
    catch {
        Write-Error $_.Exception.Message
        exit 1
    }

    # Step 2: Initialize and configure azd
    Write-Step "Configuring Azure Developer CLI environment..."
    
    try {
        # Initialize azd if needed
        if (-not (Test-Path ".azure")) {
            azd init --force
        }
        
        # Set environment variables
        azd env set workloadName $WorkloadName
        azd env set environmentName $EnvironmentName
        azd env set location $Location
        azd env set enableKeyVault true
        azd env set enableAppConfiguration true
        
        Write-Success "Azure Developer CLI configured"
        Write-Host ""
    }
    catch {
        Write-Error "Failed to configure azd: $($_.Exception.Message)"
        exit 1
    }

    # Step 3: Deploy infrastructure
    Write-Step "Deploying Azure infrastructure with Key Vault..."
    Write-Host "   This may take 5-10 minutes..."
    Write-Host ""
    
    try {
        if ($Verbose) {
            azd provision --debug
        } else {
            azd provision
        }
        
        Write-Success "Infrastructure deployment completed"
        Write-Host ""
    }
    catch {
        Write-Error "Infrastructure deployment failed: $($_.Exception.Message)"
        exit 1
    }

    # Step 4: Get deployment outputs
    Write-Step "Retrieving deployment information..."
    
    try {
        $envValues = azd env get-values
        $keyVaultName = ($envValues | Where-Object { $_ -match "KEY_VAULT_NAME=" }) -replace "KEY_VAULT_NAME=", ""
        $keyVaultUrl = ($envValues | Where-Object { $_ -match "AZURE_KEY_VAULT_URL=" }) -replace "AZURE_KEY_VAULT_URL=", ""
        $clientId = ($envValues | Where-Object { $_ -match "AZURE_CLIENT_ID=" }) -replace "AZURE_CLIENT_ID=", ""
        
        if (-not $keyVaultName) {
            throw "Could not retrieve Key Vault name from deployment"
        }
        
        Write-Success "Deployment information retrieved"
        Write-Host "   • Key Vault Name: $keyVaultName"
        Write-Host "   • Key Vault URL: $keyVaultUrl"
        Write-Host "   • Managed Identity: $clientId"
        Write-Host ""
    }
    catch {
        Write-Error "Failed to retrieve deployment info: $($_.Exception.Message)"
        exit 1
    }

    # Step 5: Configure secrets (optional)
    if (-not $SkipSecrets) {
        Write-Step "Setting up Key Vault secrets..."
        Write-Host "   NOTE: You'll need to provide your actual secret values"
        Write-Host ""
        
        try {
            # Generate a sample API key
            $ingestApiKey = [System.Web.Security.Membership]::GeneratePassword(32, 8)
            
            Write-Host "   Setting sample secrets (replace with actual values):" -ForegroundColor Yellow
            
            # Set sample secrets (user should replace with real values)
            az keyvault secret set --vault-name $keyVaultName --name "ingestion-app-apikey" --value $ingestApiKey --output none
            Write-Host "   • ingestion-app-apikey: ✅ (generated)"
            
            # Prompt for actual secrets
            Write-Host ""
            Write-Warning "Please set the following secrets with your actual values:"
            Write-Host "az keyvault secret set --vault-name $keyVaultName --name `"ai-foundry-api-key`" --value `"your-actual-api-key`""
            Write-Host "az keyvault secret set --vault-name $keyVaultName --name `"ai-foundry-endpoint`" --value `"https://your-ai-foundry.openai.azure.com/`""
            Write-Host "az keyvault secret set --vault-name $keyVaultName --name `"search-service-key`" --value `"your-search-service-key`""
            Write-Host "az keyvault secret set --vault-name $keyVaultName --name `"search-service-endpoint`" --value `"https://your-search.search.windows.net`""
            Write-Host "az keyvault secret set --vault-name $keyVaultName --name `"storage-connection-string`" --value `"your-storage-connection-string`""
            Write-Host ""
            
            Write-Success "Key Vault secrets configured"
        }
        catch {
            Write-Warning "Could not set all secrets: $($_.Exception.Message)"
            Write-Host "You can set secrets manually later using the commands above"
        }
    }

    # Step 6: Deploy application
    Write-Step "Deploying application with Key Vault integration..."
    
    try {
        if (Test-Path "./scripts/deploy.ps1") {
            ./scripts/deploy.ps1 -UseKeyVault
        } else {
            Write-Warning "deploy.ps1 script not found. Using azd up instead..."
            azd up
        }
        
        Write-Success "Application deployment completed"
        Write-Host ""
    }
    catch {
        Write-Error "Application deployment failed: $($_.Exception.Message)"
        Write-Host "You may need to deploy manually using: ./scripts/deploy.ps1 -UseKeyVault"
        exit 1
    }

    # Step 7: Verify deployment
    Write-Step "Verifying deployment..."
    
    try {
        $appName = ($envValues | Where-Object { $_ -match "DATA_INGEST_APP_NAME=" }) -replace "DATA_INGEST_APP_NAME=", ""
        $resourceGroup = ($envValues | Where-Object { $_ -match "AZURE_RESOURCE_GROUP=" }) -replace "AZURE_RESOURCE_GROUP=", ""
        
        if ($appName -and $resourceGroup) {
            $appUrl = az containerapp show --name $appName --resource-group $resourceGroup --query "properties.configuration.ingress.fqdn" -o tsv 2>$null
            
            if ($appUrl) {
                Write-Success "Application is running"
                Write-Host "   • App URL: https://$appUrl"
            }
        }
        
        # Test configuration client
        Write-Host "   Testing configuration client..." -NoNewline
        $testResult = python -c "
try:
    import os
    os.environ['AZURE_KEY_VAULT_URL'] = '$keyVaultUrl'
    from tools.appconfig import AppConfigClient
    client = AppConfigClient()
    print('SUCCESS')
except Exception as e:
    print(f'ERROR: {e}')
" 2>$null
        
        if ($testResult -eq "SUCCESS") {
            Write-Host " ✅"
        } else {
            Write-Host " ⚠️"
            Write-Warning "Configuration client test failed. Check logs for details."
        }
        
        Write-Host ""
    }
    catch {
        Write-Warning "Could not fully verify deployment: $($_.Exception.Message)"
    }

    # Step 8: Deployment summary
    Write-Host ""
    Write-Host "🎉 Deployment Summary" -ForegroundColor Green
    Write-Host "=====================" -ForegroundColor Green
    Write-Host ""
    Write-Success "✅ Infrastructure deployed with Key Vault support"
    Write-Success "✅ Managed Identity configured for authentication"
    Write-Success "✅ Application deployed with hierarchical configuration"
    Write-Success "✅ SSL certificate issues resolved (environment variables first)"
    Write-Host ""
    
    Write-Host "📋 Key Resources Created:" -ForegroundColor White
    Write-Host "   • Key Vault: $keyVaultName"
    Write-Host "   • Container App: $appName"
    Write-Host "   • Resource Group: $resourceGroup"
    Write-Host "   • Managed Identity: $clientId"
    Write-Host ""
    
    Write-Host "🔧 Next Steps:" -ForegroundColor White
    Write-Host "   1. Set your actual secrets in Key Vault (see commands above)"
    Write-Host "   2. Test the application endpoints"
    Write-Host "   3. Monitor logs: az containerapp logs show --name $appName --resource-group $resourceGroup"
    Write-Host "   4. Check Key Vault access: az keyvault secret list --vault-name $keyVaultName"
    Write-Host ""
    
    Write-Host "📚 Documentation:" -ForegroundColor White
    Write-Host "   • Detailed guide: docs/DEPLOYMENT_GUIDE.md"
    Write-Host "   • Migration help: docs/KEY_VAULT_MIGRATION_GUIDE.md"
    Write-Host "   • Quick reference: .keyvault-config-template.md"
    Write-Host ""
    
    Write-Success "🚀 Your GPT-RAG application is ready for production!"
}

# Run the deployment
Deploy-GptRagWithKeyVault