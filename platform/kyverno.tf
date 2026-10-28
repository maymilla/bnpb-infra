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

locals {
  policy_docs = {
    for f in fileset("${path.module}/../policies", "*.yaml") :
    trimsuffix(f, ".yaml") => yamldecode(replace(
      file("${path.module}/../policies/${f}"), "REGISTRY_PREFIX", var.acr_login_server
    ))
  }
}

resource "kubectl_manifest" "policy" {
  for_each = local.policy_docs

  yaml_body = yamlencode(merge(each.value, {
    spec = merge(each.value.spec, { validationActions = [var.policy_action] })
  }))

  depends_on = [helm_release.kyverno]
}