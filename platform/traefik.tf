resource "helm_release" "traefik" {
  name             = "traefik"
  namespace        = "traefik"
  create_namespace = true
  repository       = "https://traefik.github.io/charts"
  chart            = "traefik"
  version          = var.traefik_chart_version
  timeout          = 600

  values = [
    file("${path.module}/values/traefik.yaml"),
    yamlencode({
      service = {
        annotations = {
          "service.beta.kubernetes.io/azure-load-balancer-resource-group" = var.resource_group
          "service.beta.kubernetes.io/azure-pip-name"                     = var.ingress_pip_name
        }
      }
    }),
  ]

  depends_on = [kubectl_manifest.gateway_api]
}
