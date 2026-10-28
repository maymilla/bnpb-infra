output "namespaces" {
  description = "Namespace tiap environment"
  value       = { for k, ns in kubernetes_namespace_v1.env : k => ns.metadata[0].name }
}

output "hostnames" {
  description = "Hostname tiap environment, dipakai HTTPRoute di chart bnpb"
  value       = local.hostnames
}

output "urls" {
  description = "Alamat aplikasi dari internet"
  value       = { for k, h in local.hostnames : k => "http://${h}/" }
}

output "service_account" {
  description = "ServiceAccount yang wajib dipakai pod aplikasi"
  value       = var.app_service_account
}

output "secret_provider_class" {
  description = "Nama SecretProviderClass dan Secret Kubernetes hasil sinkronisasi"
  value       = "bnpb-secrets"
}

output "policy_action" {
  value = var.policy_action
}
