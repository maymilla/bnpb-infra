resource "kubectl_manifest" "app_service_account" {
  for_each = var.environments

  yaml_body = yamlencode({
    apiVersion = "v1"
    kind       = "ServiceAccount"
    metadata = {
      name      = var.app_service_account
      namespace = kubernetes_namespace_v1.env[each.key].metadata[0].name
      annotations = {
        "azure.workload.identity/client-id" = var.app_identity_client_ids[each.key]
        "azure.workload.identity/tenant-id" = var.tenant_id
      }
    }
  })
}

locals {
  secret_objects = concat(
    [{ objectName = var.jwt_secret_name, objectType = "secret", objectAlias = "jwt_private.pem" }],
    [for name in keys(var.app_secrets) : { objectName = name, objectType = "secret" }],
  )
}

resource "kubectl_manifest" "secret_provider_class" {
  for_each = var.environments

  yaml_body = yamlencode({
    apiVersion = "secrets-store.csi.x-k8s.io/v1"
    kind       = "SecretProviderClass"
    metadata = {
      name      = "bnpb-secrets"
      namespace = kubernetes_namespace_v1.env[each.key].metadata[0].name
    }
    spec = {
      provider = "azure"
      parameters = {
        usePodIdentity = "false"
        clientID       = var.app_identity_client_ids[each.key]
        keyvaultName   = var.key_vaults[each.key]
        tenantId       = var.tenant_id
        objects        = yamlencode({ array = [for o in local.secret_objects : yamlencode(o)] })
      }
      secretObjects = [{
        secretName = "bnpb-secrets"
        type       = "Opaque"
        data       = [for name, env_key in var.app_secrets : { objectName = name, key = env_key }]
      }]
    }
  })
}
