import os
import logging
from typing import Dict, Any
from azure.identity import ChainedTokenCredential, ManagedIdentityCredential, AzureCliCredential
from azure.keyvault.secrets import SecretClient
from azure.core.exceptions import AzureError

class ProductionConfigClient:
    """
    Production-ready configuration client with the following hierarchy:
    1. Environment variables (highest priority - for non-secrets)
    2. Azure Key Vault (for secrets and sensitive config)
    3. App Configuration (for non-sensitive, centralized config)
    4. Default values (lowest priority)
    """
    
    def __init__(self):
        self.credential = self._get_credential()
        self.keyvault_client = None
        self.app_config_client = None
        
        # Initialize Key Vault client
        keyvault_uri = os.environ.get('KEY_VAULT_URI')
        if keyvault_uri:
            try:
                self.keyvault_client = SecretClient(
                    vault_url=keyvault_uri,
                    credential=self.credential
                )
                logging.info("✅ Connected to Azure Key Vault")
            except Exception as e:
                logging.warning(f"⚠️  Key Vault connection failed: {e}")
        
        # Initialize App Configuration (for non-sensitive config)
        app_config_endpoint = os.environ.get('APP_CONFIG_ENDPOINT')
        if app_config_endpoint:
            try:
                from azure.appconfiguration.provider import load, SettingSelector
                from azure.appconfiguration import AzureAppConfigurationKeyVaultOptions
                
                self.app_config_client = load(
                    endpoint=app_config_endpoint,
                    credential=self.credential,
                    selects=[SettingSelector(label_filter='gpt-rag', key_filter='*')],
                    key_vault_options=AzureAppConfigurationKeyVaultOptions(
                        credential=self.credential
                    )
                )
                logging.info("✅ Connected to Azure App Configuration")
            except Exception as e:
                logging.warning(f"⚠️  App Configuration connection failed: {e}")
    
    def _get_credential(self):
        """Get Azure credential with fallback chain"""
        client_id = os.environ.get('AZURE_CLIENT_ID')
        return ChainedTokenCredential(
            ManagedIdentityCredential(client_id=client_id),
            AzureCliCredential()
        )
    
    def get(self, key: str, default: Any = None, is_secret: bool = False, type: type = str) -> Any:
        """
        Get configuration value with intelligent routing:
        - Secrets go to Key Vault
        - Non-sensitive config can come from environment or App Configuration
        """
        value = None
        
        # 1. Always check environment variables first (for overrides)
        value = os.environ.get(key)
        if value:
            logging.debug(f"Config '{key}' found in environment variables")
            return self._convert_type(value, type)
        
        # 2. Check Key Vault for secrets
        if is_secret and self.keyvault_client:
            try:
                secret = self.keyvault_client.get_secret(key.replace('_', '-').lower())
                value = secret.value
                logging.debug(f"Secret '{key}' found in Key Vault")
                return self._convert_type(value, type)
            except Exception as e:
                logging.debug(f"Secret '{key}' not found in Key Vault: {e}")
        
        # 3. Check App Configuration for non-sensitive config
        if self.app_config_client and not is_secret:
            try:
                value = self.app_config_client[key]
                logging.debug(f"Config '{key}' found in App Configuration")
                return self._convert_type(value, type)
            except Exception as e:
                logging.debug(f"Config '{key}' not found in App Configuration: {e}")
        
        # 4. Return default value
        if default is not None:
            return default
            
        raise Exception(f'Configuration variable {key} not found')
    
    def _convert_type(self, value: str, target_type: type):
        """Convert string value to target type"""
        if target_type == bool:
            return value.lower() in ['true', '1', 'yes', 'on']
        elif target_type == int:
            return int(value)
        elif target_type == float:
            return float(value)
        return value
    
    # Convenience methods for different types of configuration
    def get_secret(self, key: str, default: str = None) -> str:
        """Get a secret value from Key Vault"""
        return self.get(key, default=default, is_secret=True)
    
    def get_config(self, key: str, default: str = None) -> str:
        """Get a non-sensitive configuration value"""
        return self.get(key, default=default, is_secret=False)
    
    def get_bool(self, key: str, default: bool = False, is_secret: bool = False) -> bool:
        """Get a boolean configuration value"""
        return self.get(key, default=default, is_secret=is_secret, type=bool)
    
    def get_int(self, key: str, default: int = 0, is_secret: bool = False) -> int:
        """Get an integer configuration value"""
        return self.get(key, default=default, is_secret=is_secret, type=int)