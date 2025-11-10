#!/usr/bin/env bash
# -------------------------------------------------------------------------
# deploy.sh — validate APP_CONFIG_ENDPOINT, load App Config (label=gpt-rag), then build & push
# -------------------------------------------------------------------------

set -euo pipefail

# Toggle DEBUG for verbose output
DEBUG=${DEBUG:-false}
if [[ "$DEBUG" == "true" ]]; then
  set -x
fi

# colors
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
GREEN='\033[0;32m'
NC='\033[0m' # no color

echo
# First, check shell environment
if [[ -n "${APP_CONFIG_ENDPOINT:-}" ]]; then
  echo -e "${GREEN}✅ Using APP_CONFIG_ENDPOINT from environment: ${APP_CONFIG_ENDPOINT}${NC}"
else
  echo -e "${BLUE}🔍 Fetching APP_CONFIG_ENDPOINT from azd env…${NC}"
  envValues="$(azd env get-values 2>/dev/null || true)"
  APP_CONFIG_ENDPOINT="$(echo "$envValues" \
    | grep -i '^APP_CONFIG_ENDPOINT=' \
    | cut -d '=' -f2- \
    | tr -d '"' \
    | tr -d '[:space:]' || true)"
fi

# APP_CONFIG_ENDPOINT is now optional - the application can work with environment variables only
if [[ -z "${APP_CONFIG_ENDPOINT:-}" ]]; then
  echo -e "${YELLOW}⚠️  APP_CONFIG_ENDPOINT not found.${NC}"
  echo -e "  • ${BLUE}💡 The application will use environment variables only (recommended for local development)${NC}"
  echo -e "  • ${BLUE}To use App Configuration, set:${NC} azd env set APP_CONFIG_ENDPOINT <your-endpoint>"
  echo -e "  • ${BLUE}Or export in shell:${NC} export APP_CONFIG_ENDPOINT=<your-endpoint> before running this script."
  echo
  USE_ENV_ONLY=true
else
  echo -e "${GREEN}✅ APP_CONFIG_ENDPOINT: ${APP_CONFIG_ENDPOINT}${NC}"
  echo
  USE_ENV_ONLY=false
fi

# derive App Configuration name from endpoint (if provided)
if [[ -n "${APP_CONFIG_ENDPOINT:-}" ]]; then
  configName="${APP_CONFIG_ENDPOINT#https://}"
  configName="${configName%.azconfig.io}"
  if [[ -z "$configName" ]]; then
    echo -e "${YELLOW}⚠️  Could not parse config name from endpoint '${APP_CONFIG_ENDPOINT}'.${NC}"
    exit 1
  fi
  echo -e "${GREEN}✅ App Configuration name: ${configName}${NC}"
else
  echo -e "${BLUE}💡 Skipping App Configuration - using environment variables only${NC}"
  configName=""
fi
echo -e "${GREEN}✅ App Configuration name: ${configName}${NC}"
echo

echo -e "${BLUE}🔐 Checking Azure CLI login and subscription…${NC}"
if ! az account show >/dev/null 2>&1; then
  echo -e "${YELLOW}⚠️  Not logged in. Please run 'az login'.${NC}"
  exit 1
fi
echo -e "${GREEN}✅ Azure CLI is logged in.${NC}"
echo

# Configuration fetching logic
if [[ -n "$configName" ]]; then
  # label for your configuration keys
  label="gpt-rag"
  echo -e "${GREEN}⚙️ Loading App Configuration settings (label=${label})…${NC}"
  echo

  # helper to fetch a key (with label) from App Configuration via az CLI
  get_config_value() {
    key="$1"
    echo -e "${BLUE}🛠️  Retrieving '$key' (label=${label}) from App Configuration…${NC}" >&2
    val="$(az appconfig kv show \
      --name "$configName" \
      --key "$key" \
      --label "$label" \
      --auth-mode login \
      --query value -o tsv 2>&1)" || status=$?
    if [[ -z "${val// /}" ]]; then
      echo -e "${YELLOW}⚠️  Failed to retrieve key '$key' from App Config. CLI output: $val${NC}" >&2
      return 1
    fi
    echo "$val"
  }

  # helper to get value from App Config or environment
  get_config_or_env_value() {
    key="$1"
    # Try App Configuration first
    if val="$(get_config_value "$key" 2>/dev/null)"; then
      echo "$val"
      return 0
    fi
    # Fallback to environment variable
    if [[ -n "${!key:-}" ]]; then
      echo -e "${BLUE}✅ Using environment variable for '$key'${NC}" >&2
      echo "${!key}"
      return 0
    fi
    echo -e "${YELLOW}⚠️  Key '$key' not found in App Config or environment${NC}" >&2
    return 1
  }
else
  echo -e "${GREEN}⚙️ Loading configuration from environment variables…${NC}"
  echo

  # helper to get value from environment only
  get_config_or_env_value() {
    key="$1"
    if [[ -n "${!key:-}" ]]; then
      echo -e "${BLUE}✅ Found environment variable '$key'${NC}" >&2
      echo "${!key}"
      return 0
    fi
    echo -e "${YELLOW}⚠️  Environment variable '$key' not set${NC}" >&2
    return 1
  }
fi

# fetch required deployment settings
containerRegistryName=""
containerRegistryLoginServer=""
resourceGroupName=""
dataIngestApp=""
missing_keys=()

if ! containerRegistryName="$(get_config_or_env_value "CONTAINER_REGISTRY_NAME")"; then
  missing_keys+=("CONTAINER_REGISTRY_NAME")
fi
if ! containerRegistryLoginServer="$(get_config_or_env_value "CONTAINER_REGISTRY_LOGIN_SERVER")"; then
  missing_keys+=("CONTAINER_REGISTRY_LOGIN_SERVER")
fi
if ! resourceGroupName="$(get_config_or_env_value "AZURE_RESOURCE_GROUP")"; then
  # Try alternative key name
  if ! resourceGroupName="$(get_config_or_env_value "RESOURCE_GROUP" 2>/dev/null)"; then
    missing_keys+=("AZURE_RESOURCE_GROUP")
  fi
fi
if ! dataIngestApp="$(get_config_or_env_value "DATA_INGEST_APP_NAME")"; then
  missing_keys+=("DATA_INGEST_APP_NAME")
fi

if [[ ${#missing_keys[@]} -gt 0 ]]; then
  echo -e "${YELLOW}⚠️  Missing or invalid configuration values: ${missing_keys[*]}${NC}"
  echo -e "${BLUE}💡 Please set these as environment variables or in your App Configuration:${NC}"
  for key in "${missing_keys[@]}"; do
    echo "    $key=your-value-here"
  done
  exit 1
fi

echo -e "${GREEN}✅ All configuration values retrieved:${NC}"
echo "   containerRegistryName = $containerRegistryName"
echo "   containerRegistryLoginServer = $containerRegistryLoginServer"
echo "   resourceGroupName = $resourceGroupName"
echo "   dataIngestApp = $dataIngestApp"
echo


echo -e "${GREEN}🔐 Logging into ACR (${containerRegistryName} in ${resourceGroupName})…${NC}"
az acr login --name "${containerRegistryName}" --resource-group "${resourceGroupName}"
echo -e "${GREEN}✅ Logged into ACR.${NC}"
echo

echo -e "${BLUE}🛢️ Defining tag…${NC}"
if [[ -n "${tag:-}" ]]; then
    # Use existing environment variable
    tag="${tag}"
    echo -e "${GREEN}Using tag from environment: ${tag}${NC}"
else
    # Try Git short HEAD
    if gitShort=$(git rev-parse --short HEAD 2>/dev/null); then
        if [[ -n "$gitShort" ]]; then
            tag="$gitShort"
            echo -e "${GREEN}Using Git short HEAD as tag: ${tag}${NC}"
        else
            echo -e "${YELLOW}Could not get Git short HEAD. Generating random tag.${NC}"
            # Generate random 8-digit number between 100000 and 999999
            rand=$(od -An -N4 -tu4 /dev/urandom | tr -d ' ')
            rand=$(( rand % 900000 + 100000 ))
            tag="GPT${rand}"
            echo -e "${GREEN}Generated random tag: ${tag}${NC}"
        fi
    else
        echo -e "${YELLOW}Git command failed. Generating random tag.${NC}"
        # Generate random 8-digit number between 100000 and 999999
        rand=$(od -An -N4 -tu4 /dev/urandom | tr -d ' ')
        rand=$(( rand % 900000 + 100000 ))
        tag="GPT${rand}"
        echo -e "${GREEN}Generated random tag: ${tag}${NC}"
    fi
fi

echo -e "${GREEN}🛠️  Building Docker image…${NC}"
docker build \
  --platform linux/amd64 \
  -t "${containerRegistryLoginServer}/azure-gpt-rag/data-ingestion:${tag}" \
  .

echo
echo -e "${GREEN}📤 Pushing image…${NC}"
docker push "${containerRegistryLoginServer}/azure-gpt-rag/data-ingestion:${tag}"
echo -e "${GREEN}✅ Image pushed.${NC}"

echo
echo -e "${GREEN}🔄 Updating container app…${NC}"
az containerapp update \
  --name "${dataIngestApp}" \
  --resource-group "${resourceGroupName}" \
  --image "${containerRegistryLoginServer}/azure-gpt-rag/data-ingestion:${tag}"
echo -e "${GREEN}✅ Container app updated.${NC}"
