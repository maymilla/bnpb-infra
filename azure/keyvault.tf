data "azurerm_client_config" "current" {}

resource "azurerm_key_vault" "env" {
  for_each = var.environments

  name                       = "${var.key_vault_prefix}-${each.key}"
  resource_group_name        = local.rg
  location                   = local.location
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  soft_delete_retention_days = 7
  purge_protection_enabled   = false
}

resource "azurerm_user_assigned_identity" "app" {
  for_each = var.environments

  name                = "id-bnpb-${each.key}-app"
  resource_group_name = local.rg
  location            = local.location
}

resource "azurerm_federated_identity_credential" "app" {
  for_each = var.environments

  name                      = "aks-${each.value.namespace}-${var.app_service_account}"
  user_assigned_identity_id = azurerm_user_assigned_identity.app[each.key].id
  issuer                    = azurerm_kubernetes_cluster.aks.oidc_issuer_url
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = "system:serviceaccount:${each.value.namespace}:${var.app_service_account}"
}

resource "azurerm_role_assignment" "app_secrets_user" {
  for_each = var.environments

  scope                            = azurerm_key_vault.env[each.key].id
  role_definition_name             = "Key Vault Secrets User"
  principal_id                     = azurerm_user_assigned_identity.app[each.key].principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "secret_admins" {
  for_each = {
    for pair in setproduct(keys(var.environments), var.secret_admin_object_ids) :
    "${pair[0]}-${pair[1]}" => { env = pair[0], object_id = pair[1] }
  }

  scope                = azurerm_key_vault.env[each.value.env].id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = each.value.object_id
  principal_type       = "User"
}

# Vault infra, terpisah dari vault aplikasi: token runner GitLab. Identity VM runner hanya boleh membaca vault ini.
resource "azurerm_key_vault" "ops" {
  name                       = "${var.key_vault_prefix}-ops"
  resource_group_name        = local.rg
  location                   = local.location
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  soft_delete_retention_days = 7
  purge_protection_enabled   = false
}

resource "azurerm_role_assignment" "ops_secret_admins" {
  for_each = toset(var.secret_admin_object_ids)

  scope                = azurerm_key_vault.ops.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = each.value
  principal_type       = "User"
}
