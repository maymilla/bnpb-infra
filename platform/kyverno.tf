# Hanya engine Kyverno. Policy di policies/ diterapkan Flux (Kustomization policies di deploy/flux/).
resource "helm_release" "kyverno" {
  name             = "kyverno"
  namespace        = "kyverno"
  create_namespace = true
  repository       = "https://kyverno.github.io/kyverno/"
  chart            = "kyverno"
  version          = var.kyverno_chart_version
  values           = [file("${path.module}/values/kyverno.yaml")]
  timeout          = 600
}
