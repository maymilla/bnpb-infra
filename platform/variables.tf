variable "kubeconfig_path" {
  description = "Path kubeconfig AKS, dibuat job pipeline dengan az aks get-credentials"
  type        = string
  default     = "../.kube/config"
}

variable "traefik_chart_version" {
  description = "Versi chart traefik/traefik (Traefik Proxy v3.7.13)"
  type        = string
  default     = "41.5.0"
}

variable "ingress_ip" {
  description = "IP publik statis untuk Traefik"
  type        = string
}

variable "ingress_pip_name" {
  description = "Nama resource IP publik di Azure"
  type        = string
}

variable "resource_group" {
  description = "Resource group tempat IP publik berada"
  type        = string
}

variable "environments" {
  description = "Environment aplikasi: namespace dan awalan hostname-nya"
  type = map(object({
    namespace = string
    subdomain = string
  }))
  default = {
    dev = {
      namespace = "bnpb-dev"
      subdomain = "dev"
    }
    prod = {
      namespace = "bnpb-prod"
      subdomain = "prod"
    }
  }
}

variable "kyverno_chart_version" {
  description = "Versi chart kyverno/kyverno (3.9.2 = Kyverno v1.19.2)"
  type        = string
  default     = "3.9.2"
}

variable "policy_action" {
  description = "Aksi semua policy Kyverno: Audit (hanya mencatat) atau Deny (menolak). Ganti lewat commit."
  type        = string
  default     = "Audit"

  validation {
    condition     = contains(["Audit", "Deny"], var.policy_action)
    error_message = "policy_action harus Audit atau Deny."
  }
}

variable "acr_login_server" {
  description = "Alamat ACR, satu-satunya registry yang diizinkan Kyverno"
  type        = string
}

variable "tenant_id" {
  description = "Tenant Entra ID"
  type        = string
}

variable "key_vaults" {
  description = "Nama Key Vault per environment"
  type        = map(string)
}

variable "app_identity_client_ids" {
  description = "Client ID identity aplikasi per environment"
  type        = map(string)
}

variable "app_service_account" {
  description = "Nama ServiceAccount aplikasi (harus sama dengan federated credential di azure/)"
  type        = string
  default     = "bnpb-app"
}

variable "jwt_secret_name" {
  description = "Nama secret kunci privat JWT di Key Vault. Dipasang sebagai file jwt_private.pem"
  type        = string
  default     = "jwt-private-key"
}

variable "app_secrets" {
  description = "Secret di Key Vault (nama) -> key di Secret Kubernetes bnpb-secrets (nama env var)"
  type        = map(string)
  default = {
    "mongo-root-username" = "MONGO_ROOT_USERNAME"
    "mongo-root-password" = "MONGO_ROOT_PASSWORD"
    "mongo-app-username"  = "MONGO_APP_USERNAME"
    "mongo-app-password"  = "MONGO_APP_PASSWORD"
    "bmkg-api-key"        = "BMKG_API_KEY"
    "pvmbg-token"         = "PVMBG_TOKEN"
    "pvmbg-admin-token"   = "PVMBG_ADMIN_TOKEN"
    "client-media-id"     = "CLIENT_MEDIA_ID"
    "client-media-secret" = "CLIENT_MEDIA_SECRET"
    "client-field-id"     = "CLIENT_FIELD_ID"
    "client-field-secret" = "CLIENT_FIELD_SECRET"
    "client-ops-id"       = "CLIENT_OPS_ID"
    "client-ops-secret"   = "CLIENT_OPS_SECRET"
  }
}

locals {
  ip_dashed = replace(var.ingress_ip, ".", "-")
  hostnames = { for k, e in var.environments : k => "${e.subdomain}.${local.ip_dashed}.sslip.io" }
}
