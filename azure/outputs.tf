output "resource_group" {
  value = local.rg
}

output "aks_name" {
  value = azurerm_kubernetes_cluster.aks.name
}

output "kubernetes_version" {
  value = azurerm_kubernetes_cluster.aks.current_kubernetes_version
}

output "acr_login_server" {
  description = "Prefix image yang boleh berjalan di cluster"
  value       = azurerm_container_registry.acr.login_server
}

output "acr_name" {
  value = azurerm_container_registry.acr.name
}

output "ingress_ip" {
  value = azurerm_public_ip.ingress.ip_address
}

output "ingress_pip_name" {
  value = azurerm_public_ip.ingress.name
}

output "tenant_id" {
  value = data.azurerm_client_config.current.tenant_id
}

output "app_service_account" {
  value = var.app_service_account
}

output "key_vaults" {
  description = "Nama Key Vault per environment"
  value       = { for k, v in azurerm_key_vault.env : k => v.name }
}

output "app_identity_client_ids" {
  description = "Client ID identity aplikasi per environment, dipasang di anotasi ServiceAccount"
  value       = { for k, v in azurerm_user_assigned_identity.app : k => v.client_id }
}
