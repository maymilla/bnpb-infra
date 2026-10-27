data "azurerm_resource_group" "main" {
  name = var.resource_group_name
}

locals {
  location = data.azurerm_resource_group.main.location
  rg       = data.azurerm_resource_group.main.name
}

resource "azurerm_container_registry" "acr" {
  name                = var.acr_name
  resource_group_name = local.rg
  location            = local.location
  sku                 = "Basic"
  admin_enabled       = false # login hanya lewat identity, tanpa username/password
}

resource "azurerm_kubernetes_cluster" "aks" {
  name                = "aks-bnpb"
  resource_group_name = local.rg
  location            = local.location
  dns_prefix          = "bnpb"
  kubernetes_version  = var.kubernetes_version
  sku_tier            = "Free"

  default_node_pool {
    name                        = "system"
    vm_size                     = var.node_vm_size
    node_count                  = var.node_count
    os_disk_size_gb             = 64
    temporary_name_for_rotation = "tmpsystem"

    upgrade_settings {
      max_surge = "10%"
    }
  }

  identity {
    type = "SystemAssigned"
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    load_balancer_sku   = "standard"
  }

  role_based_access_control_enabled = true
  local_account_disabled = false

  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  key_vault_secrets_provider {
    secret_rotation_enabled  = true
    secret_rotation_interval = "2m"
  }
}

resource "azurerm_role_assignment" "aks_acr_pull" {
  scope                            = azurerm_container_registry.acr.id
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_kubernetes_cluster.aks.kubelet_identity[0].object_id
  skip_service_principal_aad_check = true
}

resource "azurerm_public_ip" "ingress" {
  name                = "pip-bnpb-ingress"
  resource_group_name = local.rg
  location            = local.location
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_role_assignment" "aks_network" {
  scope                            = data.azurerm_resource_group.main.id
  role_definition_name             = "Network Contributor"
  principal_id                     = azurerm_kubernetes_cluster.aks.identity[0].principal_id
  skip_service_principal_aad_check = true
}
