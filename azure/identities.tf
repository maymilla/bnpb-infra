data "azurerm_user_assigned_identity" "pipeline" {
  name                = var.pipeline_identity_name
  resource_group_name = local.rg
}

# Akses Kubernetes lewat Azure RBAC: pipeline infra (job platform memasang CRD, Kyverno, Flux) dan anggota kelompok
resource "azurerm_role_assignment" "aks_admin_pipeline" {
  scope                            = azurerm_kubernetes_cluster.aks.id
  role_definition_name             = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id                     = data.azurerm_user_assigned_identity.pipeline.principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "aks_admin_members" {
  for_each = toset(var.secret_admin_object_ids)

  scope                = azurerm_kubernetes_cluster.aks.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = each.value
  principal_type       = "User"
}

resource "azurerm_role_assignment" "aks_user_members" {
  for_each = toset(var.secret_admin_object_ids)

  scope                = azurerm_kubernetes_cluster.aks.id
  role_definition_name = "Azure Kubernetes Service Cluster User Role"
  principal_id         = each.value
  principal_type       = "User"
}

# Pipeline bnpb-app hanya boleh push image, tanpa akses ke cluster atau resource lain
resource "azurerm_user_assigned_identity" "app_push" {
  name                = "id-bnpb-app-push"
  resource_group_name = local.rg
  location            = local.location
}

resource "azurerm_federated_identity_credential" "app_push" {
  name                      = "gitlab-bnpb-app-main"
  user_assigned_identity_id = azurerm_user_assigned_identity.app_push.id
  issuer                    = var.gitlab_url
  audience                  = [var.gitlab_url]
  subject                   = "project_path:${var.gitlab_group}/bnpb-app:ref_type:branch:ref:main"
}

resource "azurerm_role_assignment" "app_push_acr" {
  scope                            = azurerm_container_registry.acr.id
  role_definition_name             = "AcrPush"
  principal_id                     = azurerm_user_assigned_identity.app_push.principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_user_assigned_identity" "loadtest" {
  name                = "id-bnpb-loadtest"
  resource_group_name = local.rg
  location            = local.location
}

resource "azurerm_federated_identity_credential" "loadtest" {
  name                      = "gitlab-bnpb-app-main"
  user_assigned_identity_id = azurerm_user_assigned_identity.loadtest.id
  issuer                    = var.gitlab_url
  audience                  = [var.gitlab_url]
  subject                   = "project_path:${var.gitlab_group}/bnpb-app:ref_type:branch:ref:main"
}

resource "azurerm_role_assignment" "loadtest_secrets" {
  for_each = toset(var.loadtest_secrets)

  scope                            = "${azurerm_key_vault.env["dev"].id}/secrets/${each.value}"
  role_definition_name             = "Key Vault Secrets User"
  principal_id                     = azurerm_user_assigned_identity.loadtest.principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_user_assigned_identity" "acr_cleanup" {
  name                = "id-bnpb-acr-cleanup"
  resource_group_name = local.rg
  location            = local.location
}

resource "azurerm_federated_identity_credential" "acr_cleanup" {
  name                      = "gitlab-bnpb-infra-main"
  user_assigned_identity_id = azurerm_user_assigned_identity.acr_cleanup.id
  issuer                    = var.gitlab_url
  audience                  = [var.gitlab_url]
  subject                   = "project_path:${var.gitlab_group}/bnpb-infra:ref_type:branch:ref:main"
}

resource "azurerm_role_assignment" "acr_cleanup" {
  for_each = toset(["AcrPush", "AcrDelete"])

  scope                            = azurerm_container_registry.acr.id
  role_definition_name             = each.value
  principal_id                     = azurerm_user_assigned_identity.acr_cleanup.principal_id
  skip_service_principal_aad_check = true
}

# Flux image-reflector-controller membaca tag di ACR untuk image automation dev
resource "azurerm_user_assigned_identity" "flux" {
  name                = "id-bnpb-flux"
  resource_group_name = local.rg
  location            = local.location
}

resource "azurerm_federated_identity_credential" "flux" {
  name                      = "aks-flux-system-${var.flux_image_reflector_sa}"
  user_assigned_identity_id = azurerm_user_assigned_identity.flux.id
  issuer                    = azurerm_kubernetes_cluster.aks.oidc_issuer_url
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = "system:serviceaccount:flux-system:${var.flux_image_reflector_sa}"
}

resource "azurerm_role_assignment" "flux_acr" {
  scope                            = azurerm_container_registry.acr.id
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_user_assigned_identity.flux.principal_id
  skip_service_principal_aad_check = true
}
