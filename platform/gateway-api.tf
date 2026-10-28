data "kubectl_file_documents" "gateway_api" {
  content = file("${path.module}/manifests/gateway-api-v1.5.1-standard-install.yaml")
}

resource "kubectl_manifest" "gateway_api" {
  for_each  = data.kubectl_file_documents.gateway_api.manifests
  yaml_body = each.value

  server_side_apply = true
  force_conflicts   = true
}
