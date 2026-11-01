# Ditegakkan Cilium. Semua ingress ke pod aplikasi ditolak kecuali dari Traefik. Lalu lintas antar-pod
# (client-api -> aggregator, aggregator -> mongodb, consumer -> kafka, ...) dibuka NetworkPolicy di chart.

resource "kubernetes_network_policy_v1" "default_deny_ingress" {
  for_each = var.environments

  metadata {
    name      = "default-deny-ingress"
    namespace = kubernetes_namespace_v1.env[each.key].metadata[0].name
  }

  spec {
    pod_selector {}
    policy_types = ["Ingress"]
  }
}

resource "kubernetes_network_policy_v1" "default_deny_egress" {
  for_each = var.environments

  metadata {
    name      = "default-deny-egress"
    namespace = kubernetes_namespace_v1.env[each.key].metadata[0].name
  }

  spec {
    pod_selector {}
    policy_types = ["Egress"]
  }
}

resource "kubernetes_network_policy_v1" "allow_from_traefik" {
  for_each = var.environments

  metadata {
    name      = "allow-from-traefik"
    namespace = kubernetes_namespace_v1.env[each.key].metadata[0].name
  }

  spec {
    pod_selector {}
    policy_types = ["Ingress"]

    ingress {
      from {
        namespace_selector {
          match_labels = { "kubernetes.io/metadata.name" = helm_release.traefik.namespace }
        }
      }
    }
  }
}
