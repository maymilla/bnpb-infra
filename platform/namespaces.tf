resource "kubernetes_namespace_v1" "env" {
  for_each = var.environments

  metadata {
    name = each.value.namespace
    labels = {
      "bnpb.io/env"                  = each.key
      "app.kubernetes.io/part-of"    = "bnpb-hazard-gateway"
      "app.kubernetes.io/managed-by" = "opentofu"
    }
  }
}
