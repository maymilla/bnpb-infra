# Sertifikat HTTPS dari Let's Encrypt, divalidasi HTTP-01 lewat listener web di Gateway bnpb.
# Solver dibuat di namespace bnpb-*, jadi image-nya harus dari ACR (ci/mirror-images.txt) dan lolos policy.

resource "helm_release" "cert_manager" {
  name             = "cert-manager"
  namespace        = "cert-manager"
  create_namespace = true
  repository       = "https://charts.jetstack.io"
  chart            = "cert-manager"
  version          = var.cert_manager_chart_version
  timeout          = 600

  values = [
    file("${path.module}/values/cert-manager.yaml"),
    yamlencode({
      acmesolver = {
        image = { repository = "${var.acr_login_server}/mirror/cert-manager-acmesolver" }
      }
    }),
  ]

  depends_on = [kubectl_manifest.gateway_api]
}

resource "kubectl_manifest" "cluster_issuer" {
  for_each = {
    letsencrypt-staging = "https://acme-staging-v02.api.letsencrypt.org/directory"
    letsencrypt-prod    = "https://acme-v02.api.letsencrypt.org/directory"
  }

  yaml_body = yamlencode({
    apiVersion = "cert-manager.io/v1"
    kind       = "ClusterIssuer"
    metadata   = { name = each.key }
    spec = {
      acme = {
        server              = each.value
        privateKeySecretRef = { name = "${each.key}-account" }
        solvers = [{
          http01 = {
            gatewayHTTPRoute = {
              # Tanpa namespace: Gateway bnpb di namespace yang sama dengan Certificate
              parentRefs = [{ kind = "Gateway", name = "bnpb", sectionName = "web" }]
            }
          }
        }]
      }
    }
  })

  depends_on = [helm_release.cert_manager]
}

resource "kubectl_manifest" "certificate" {
  for_each = var.environments

  yaml_body = yamlencode({
    apiVersion = "cert-manager.io/v1"
    kind       = "Certificate"
    metadata = {
      name      = local.tls_secret
      namespace = kubernetes_namespace_v1.env[each.key].metadata[0].name
    }
    spec = {
      secretName = local.tls_secret
      dnsNames   = [local.hostnames[each.key]]
      issuerRef  = { kind = "ClusterIssuer", name = var.tls_issuer }
    }
  })

  depends_on = [kubectl_manifest.cluster_issuer, kubectl_manifest.gateway]
}
