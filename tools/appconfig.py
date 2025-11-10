import os
import logging
from typing import Dict, Any, Optional
from azure.identity import ChainedTokenCredential, ManagedIdentityCredential, AzureCliCredential
from azure.identity.aio import ChainedTokenCredential as AsyncChainedTokenCredential, ManagedIdentityCredential as AsyncManagedIdentityCredential, AzureCliCredential as AsyncAzureCliCredential
from azure.appconfiguration import AzureAppConfigurationClient
from azure.keyvault.secrets import SecretClient
from azure.core.exceptions import AzureError
from azure.appconfiguration.provider import (
    AzureAppConfigurationKeyVaultOptions,
    load,
    SettingSelector
)
from tenacity import retry, wait_random_exponential, stop_after_attempt, RetryError
import time

class AppConfigClient:
    """
    Production-ready configuration client with hierarchical configuration loading.
    
    Configuration Priority Order:
    1. Environment variables (highest priority - for overrides and local development)
    2. Azure Key Vault (for secrets - using Managed Identity)
    3. Azure App Configuration (for non-sensitive settings - optional)
    4. Default values (fallback)
    
    Features:
    ✅ Resolves SSL certificate issues (environment variables first)
    ✅ Secure secret management with Azure Key Vault
    ✅ Managed Identity authentication (no connection strings)
    ✅ Graceful fallback when services are unavailable
    ✅ Configuration caching for performance
    ✅ Backward compatibility with existing deployments
    """

    credential = None
    aiocredential = None
    _config_cache: Dict[str, Any] = {}
    _cache_ttl = 300  # 5 minutes
    _cache_timestamps: Dict[str, float] = {}

    def __init__(self):
        """
        Initialize the production configuration client.
        """
        # Azure credentials setup
        try:
            self.tenant_id = os.environ.get('AZURE_TENANT_ID', "")
        except Exception as e:
            raise e
        
        try:
            self.client_id = os.environ.get('AZURE_CLIENT_ID', "")
        except Exception as e:
            raise e
        
        # Environment variables are now prioritized by default 
        self.allow_env_vars = True
        
        # Legacy support: respect the allow_environment_variables flag if set
        if "allow_environment_variables" in os.environ:
            legacy_flag = bool(os.environ["allow_environment_variables"])
            if not legacy_flag:
                logging.warning("⚠️  allow_environment_variables=false detected. This may cause issues with the new environment-first approach.")
            self.allow_env_vars = legacy_flag

        # Key Vault configuration
        self.key_vault_url = os.environ.get('AZURE_KEY_VAULT_URL', '')
        self.key_vault_client = None

        endpoint = os.getenv("APP_CONFIG_ENDPOINT")

        # APP_CONFIG_ENDPOINT is now optional - if not provided, use environment variables + Key Vault
        if not endpoint:
            logging.info("💡 APP_CONFIG_ENDPOINT not set. Using environment variables + Key Vault mode.")
            self._setup_key_vault_only_client()
            return

        # Setup credentials for both services
        self._setup_credentials()
        
        # Initialize Key Vault client if configured
        if self.key_vault_url:
            self._setup_key_vault_client()
        
        # Setup App Configuration (with graceful fallback)
        self._setup_app_configuration(endpoint)

    def _setup_credentials(self):
        """Setup Azure credentials for Managed Identity and CLI fallback."""
        self.credential = ChainedTokenCredential(
            ManagedIdentityCredential(client_id=self.client_id) if self.client_id else ManagedIdentityCredential(),
            AzureCliCredential()
        )
        self.aiocredential = AsyncChainedTokenCredential(
            AsyncManagedIdentityCredential(client_id=self.client_id) if self.client_id else AsyncManagedIdentityCredential(),
            AsyncAzureCliCredential()
        )

    def _setup_key_vault_client(self):
        """Initialize Key Vault client with Managed Identity."""
        try:
            if not self.credential:
                self._setup_credentials()
            
            self.key_vault_client = SecretClient(
                vault_url=self.key_vault_url,
                credential=self.credential
            )
            logging.info(f"✅ Key Vault client initialized: {self.key_vault_url}")
        except Exception as e:
            logging.warning(f"⚠️  Failed to initialize Key Vault client: {e}")
            self.key_vault_client = None

    def _setup_key_vault_only_client(self):
        """Setup client with Key Vault support but no App Configuration."""
        logging.info("🔧 Setting up environment variables + Key Vault mode")
        self._setup_credentials()
        if self.key_vault_url:
            self._setup_key_vault_client()
        else:
            logging.info("💡 AZURE_KEY_VAULT_URL not set. Using environment variables only.")
        self.client = None  # No App Configuration

    def _setup_app_configuration(self, endpoint):
        """Setup App Configuration with graceful fallback."""
        app_label_selector = SettingSelector(label_filter='gpt-rag-ingestion', key_filter='*')
        base_label_selector = SettingSelector(label_filter='gpt-rag', key_filter='*')
        no_label_selector = SettingSelector(label_filter=None, key_filter='*')

        try:
            self.client = load(
                selects=[app_label_selector, base_label_selector, no_label_selector],
                endpoint=endpoint,
                credential=self.credential,
                key_vault_options=AzureAppConfigurationKeyVaultOptions(credential=self.credential),
            )
            logging.info("✅ Successfully connected to Azure App Configuration")
        except Exception as e:
            logging.warning(
                f"⚠️  Unable to connect to Azure App Configuration: {e}. Trying fallback options..."
            )
            # Fallback to connection string if provided
            connection_string = os.environ.get("AZURE_APPCONFIG_CONNECTION_STRING")
            if connection_string:
                try:
                    self.client = load(
                        connection_string=connection_string,
                        key_vault_options=AzureAppConfigurationKeyVaultOptions(credential=self.credential),
                    )
                    logging.info("✅ Connected to Azure App Configuration via connection string")
                except Exception as e2:
                    logging.warning(
                        f"⚠️  Unable to connect to Azure App Configuration via connection string: {e2}. Using environment + Key Vault mode."
                    )
                    self._setup_key_vault_only_client()
            else:
                logging.info("🔧 Using environment variables + Key Vault mode")
                self._setup_key_vault_only_client()

    def _setup_environment_only_client(self):
        """Legacy method - now redirects to Key Vault enabled setup"""
        logging.info("🔧 Setting up environment + Key Vault configuration client")
        self._setup_key_vault_only_client()

    def _get_from_key_vault(self, key: str) -> Optional[str]:
        """
        Retrieve a secret from Azure Key Vault with caching.
        
        Args:
            key: The secret name to retrieve
            
        Returns:
            Secret value if found, None otherwise
        """
        if not self.key_vault_client:
            return None
            
        # Check cache first
        cache_key = f"kv_{key}"
        if cache_key in self._config_cache:
            timestamp = self._cache_timestamps.get(cache_key, 0)
            if time.time() - timestamp < self._cache_ttl:
                return self._config_cache[cache_key]
        
        try:
            secret = self.key_vault_client.get_secret(key)
            value = secret.value
            
            # Cache the result
            self._config_cache[cache_key] = value
            self._cache_timestamps[cache_key] = time.time()
            
            logging.debug(f"🔑 Retrieved secret '{key}' from Key Vault")
            return value
        except Exception as e:
            logging.debug(f"🔑 Secret '{key}' not found in Key Vault: {e}")
            return None

    def get(self, key: str, default: Any = None, type: type = str, allow_none : bool = False) -> Any:
        return self.get_value(key, default=default, allow_none=allow_none, type=type)

    def get_value(self, key: str, default: str = None, allow_none: bool = False, type: type = str) -> str:
        """
        Hierarchical configuration retrieval with the following priority:
        1. Environment variables (highest priority - for overrides)
        2. Azure Key Vault (for secrets)
        3. Azure App Configuration (for non-sensitive settings)
        4. Default values (fallback)
        """

        if key is None:
            raise Exception('The key parameter is required for get_value().')

        value = None

        # PRIORITY 1: Check environment variables first (highest priority)
        value = os.environ.get(key)
        if value is not None:
            logging.debug(f"📍 Config '{key}' loaded from environment variables")
            return self._convert_value(value, type, allow_none)
        
        # PRIORITY 2: Check Key Vault for secrets
        if self.key_vault_client:
            # Common secret naming patterns
            secret_keys = [
                key,  # Exact match
                key.lower(),  # Lowercase
                key.replace('_', '-'),  # Dashes instead of underscores
                key.lower().replace('_', '-')  # Both lowercase and dashes
            ]
            
            for secret_key in secret_keys:
                kv_value = self._get_from_key_vault(secret_key)
                if kv_value is not None:
                    logging.debug(f"🔑 Config '{key}' loaded from Key Vault (secret: {secret_key})")
                    return self._convert_value(kv_value, type, allow_none)
        
        # PRIORITY 3: Check App Configuration (if available)
        if self.client is not None:
            try:
                if hasattr(self.client, '__getitem__'):
                    # Standard Azure App Configuration client
                    value = self.client[key]
                    if value is not None:
                        logging.debug(f"⚙️  Config '{key}' loaded from App Configuration")
                        return self._convert_value(value, type, allow_none)
                else:
                    # Fallback for other client types
                    value = self.get_config_with_retry(name=key)
                    if value is not None:
                        logging.debug(f"⚙️  Config '{key}' loaded from App Configuration (retry)")
                        return self._convert_value(value, type, allow_none)
            except Exception as e:
                logging.debug(f"App Configuration lookup failed for '{key}': {e}")
                value = None

        # PRIORITY 4: Use default value if provided
        if default is not None:
            logging.debug(f"🔧 Config '{key}' using default value")
            return self._convert_value(default, type, allow_none)
        
        # No value found anywhere
        if allow_none:
            return None
        else:
            raise ValueError(f"Configuration key '{key}' not found in environment variables, Key Vault, App Configuration, or defaults")

    def _convert_value(self, value: Any, target_type: type = str, allow_none: bool = False) -> Any:
        """Convert configuration value to the requested type."""
        if value is None:
            if allow_none:
                return None
            else:
                raise ValueError("Value is None but allow_none=False")
        
        if target_type is None or target_type is str:
            return str(value)
        elif target_type is bool:
            if isinstance(value, str):
                return value.lower() in ['true', '1', 'yes', 'on']
            return bool(value)
        else:
            try:
                return target_type(value)
            except ValueError as e:
                raise Exception(f'Value could not be converted to {target_type.__name__}. Error: {e}')
        
    def retry_before_sleep(self, retry_state):
        # Log the outcome of each retry attempt.
        message = f"""Retrying {retry_state.fn}:
                        attempt {retry_state.attempt_number}
                        ended with: {retry_state.outcome}"""
        if retry_state.outcome.failed:
            ex = retry_state.outcome.exception()
            message += f"; Exception: {ex.__class__.__name__}: {ex}"
        if retry_state.attempt_number < 1:
            logging.info(message)
        else:
            logging.warning(message)

    @retry(
        wait=wait_random_exponential(multiplier=1, max=5),
        stop=stop_after_attempt(5),
        before_sleep=retry_before_sleep
    )
    def get_config_with_retry(self, name):
        try:
            return self.client[name]
        except RetryError:
            raise

    # Helper functions for reading environment variables
    def read_env_variable(self, var_name, default=None):
        value = self.get_value(var_name, default)
        return value.strip() if value else default

    def read_env_list(self, var_name):
        value = self.get_value(var_name, "")
        return [item.strip() for item in value.split(",") if item.strip()]

    def read_env_boolean(self, var_name, default=False):
        value = self.get_value(var_name, str(default)).strip().lower()
        return value in ['true', '1', 'yes']