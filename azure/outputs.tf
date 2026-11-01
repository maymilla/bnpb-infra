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

output "aks_id" {
  value = azurerm_kubernetes_cluster.aks.id
}

output "app_push_client_id" {
  description = "Client ID identity pipeline bnpb-app (AZURE_APP_PUSH_CLIENT_ID di CI variable bnpb-app)"
  value       = azurerm_user_assigned_identity.app_push.client_id
}

output "flux_identity_client_id" {
  description = "Client ID identity Flux image-reflector-controller, dipasang di anotasi ServiceAccount-nya"
  value       = azurerm_user_assigned_identity.flux.client_id
}

output "key_vault_ops" {
  description = "Key Vault infra (token runner)"
  value       = azurerm_key_vault.ops.name
}

# Dinonaktifkan bersama runner.tf
/*
output "runner_vm_name" {
  value = azurerm_linux_virtual_machine.runner.name
}

output "runner_public_ip" {
  description = "IP keluar runner (koneksi masuk ditolak NSG)"
  value       = azurerm_public_ip.runner.ip_address
}
*/

output "loadtest_client_id" {
  description = "Client ID identity job load test bnpb-app (AZURE_LOADTEST_CLIENT_ID di CI variable bnpb-app, environment dev)"
  value       = azurerm_user_assigned_identity.loadtest.client_id
}

output "acr_cleanup_client_id" {
  description = "Client ID identity job acr-retention (AZURE_ACR_CLEANUP_CLIENT_ID di CI variable bnpb-infra)"
  value       = azurerm_user_assigned_identity.acr_cleanup.client_id
}
