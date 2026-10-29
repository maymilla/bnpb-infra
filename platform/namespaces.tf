resource "kubernetes_namespace_v1" "env" {
  for_each = var.environments

  metadata {
    name = each.value.namespace
    labels = {
      "bnpb.io/env"                  = each.key
      "app.kubernetes.io/part-of"    = "bnpb-hazard-gateway"
      "app.kubernetes.io/managed-by" = "opentofu"
      # Pod Security Admission restricted (drop ALL, seccomp RuntimeDefault, non-root).
      # Baru warn + audit; enforce ditambahkan setelah semua chart lolos.
      "pod-security.kubernetes.io/warn"  = "restricted"
      "pod-security.kubernetes.io/audit" = "restricted"
    }
  }
}
