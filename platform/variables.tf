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

variable "cert_manager_chart_version" {
  description = "Versi chart cert-manager. Samakan tag acmesolver di ci/mirror-images.txt"
  type        = string
  default     = "v1.21.3"
}

variable "tls_issuer" {
  description = "ClusterIssuer untuk sertifikat: letsencrypt-staging (uji, tidak dipercaya browser) atau letsencrypt-prod"
  type        = string
  default     = "letsencrypt-staging"

  validation {
    condition     = contains(["letsencrypt-staging", "letsencrypt-prod"], var.tls_issuer)
    error_message = "tls_issuer harus letsencrypt-staging atau letsencrypt-prod."
  }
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
  description = "Aksi semua policy Kyverno: Audit (hanya mencatat) atau Deny (menolak). Masuk ke ConfigMap cluster-vars, diterapkan Flux. Ganti lewat commit."
  type        = string
  default     = "Deny"

  validation {
    condition     = contains(["Audit", "Deny"], var.policy_action)
    error_message = "policy_action harus Audit atau Deny."
  }
}

variable "acr_login_server" {
  description = "Alamat ACR, satu-satunya registry yang diizinkan Kyverno"
  type        = string
}

variable "flux_chart_version" {
  description = "Versi chart fluxcd-community/flux2 (2.19.1 = Flux v2.9.5)"
  type        = string
  default     = "2.19.1"
}

variable "flux_identity_client_id" {
  description = "Client ID id-bnpb-flux (output azure/), dipakai image-reflector-controller membaca tag di ACR"
  type        = string
}

variable "flux_git_url" {
  description = "URL repo bnpb-infra untuk Flux. HTTPS karena port 22 gitlab-edu tertutup dari luar ITB. Pakai ssh://git@gitlab-edu.itb.ac.id/... kalau SSH terbuka dari AKS"
  type        = string
  default     = "https://gitlab-edu.itb.ac.id/IF4054-2026-T1-13523050-13523058/bnpb-infra.git"
}

variable "flux_git_branch" {
  description = "Branch yang dibaca Flux dan menjadi tujuan commit image automation"
  type        = string
  default     = "main"
}

variable "flux_git_secret" {
  description = "Secret di flux-system berisi kredensial git, dibuat manual supaya tidak masuk state. HTTPS: username dan password. SSH: identity, identity.pub, known_hosts"
  type        = string
  default     = "flux-git-auth"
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
    "mongo-auth-username" = "MONGO_AUTH_USERNAME"
    "mongo-auth-password" = "MONGO_AUTH_PASSWORD"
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
  ip_dashed  = replace(var.ingress_ip, ".", "-")
  hostnames  = { for k, e in var.environments : k => "${e.subdomain}.${local.ip_dashed}.sslip.io" }
  tls_secret = "bnpb-tls"
}
