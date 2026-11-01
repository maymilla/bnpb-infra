resource "kubectl_manifest" "gateway" {
  for_each = var.environments

  yaml_body = yamlencode({
    apiVersion = "gateway.networking.k8s.io/v1"
    kind       = "Gateway"
    metadata = {
      name      = "bnpb"
      namespace = kubernetes_namespace_v1.env[each.key].metadata[0].name
    }
    spec = {
      gatewayClassName = "traefik"
      listeners = [
        {
          name     = "web"
          protocol = "HTTP"
          port     = 8000
          hostname = local.hostnames[each.key]
          allowedRoutes = {
            namespaces = { from = "Same" }
          }
        },
        {
          name     = "websecure"
          protocol = "HTTPS"
          port     = 8443
          hostname = local.hostnames[each.key]
          tls = {
            mode            = "Terminate"
            certificateRefs = [{ name = local.tls_secret }]
          }
          allowedRoutes = {
            namespaces = { from = "Same" }
          }
        },
      ]
    }
  })

  depends_on = [helm_release.traefik]
}
