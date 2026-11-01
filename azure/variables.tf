variable "resource_group_name" {
  description = "Resource group buatan bootstrap. Lokasinya juga dipakai untuk semua resource."
  type        = string
}

variable "acr_name" {
  description = "Nama Azure Container Registry. Harus unik di seluruh Azure, huruf kecil dan angka saja."
  type        = string
  default     = "bnpbg06tubes1"
}

variable "kubernetes_version" {
  description = "Versi minor Kubernetes. 1.35 adalah versi tertinggi yang didukung Kyverno 1.19."
  type        = string
  default     = "1.35"
}

variable "node_vm_size" {
  description = "Ukuran VM node. Cek ketersediaan di region: az vm list-skus -l <region> --size Standard_B -o table"
  type        = string
  default     = "Standard_B2as_v2"
}

variable "node_count" {
  description = "Jumlah node. Total vCPU (node_count x 2) harus muat di kuota subscription."
  type        = number
  default     = 2
}

variable "environments" {
  description = "Environment aplikasi dan namespace-nya. Harus sama dengan platform/variables.tf"
  type = map(object({
    namespace = string
  }))
  default = {
    dev  = { namespace = "bnpb-dev" }
    prod = { namespace = "bnpb-prod" }
  }
}

variable "key_vault_prefix" {
  description = "Awalan nama Key Vault (unik di seluruh Azure, maksimal 19 karakter). Hasilnya <prefix>-dev dan <prefix>-prod"
  type        = string
  default     = "kv-bnpb-g06"
}

variable "app_service_account" {
  description = "Nama ServiceAccount yang dipakai semua pod aplikasi untuk membaca Key Vault"
  type        = string
  default     = "bnpb-app"
}

variable "secret_admin_object_ids" {
  description = "Object ID akun Entra anggota kelompok (az ad signed-in-user show --query id -o tsv). Boleh mengisi Key Vault dan menjadi admin Kubernetes lewat Azure RBAC"
  type        = list(string)
  default     = []
}

variable "pipeline_identity_name" {
  description = "Managed identity pipeline bnpb-infra buatan bootstrap. Diberi akses admin Kubernetes lewat Azure RBAC"
  type        = string
  default     = "id-bnpb-gitlab"
}

variable "gitlab_url" {
  description = "URL instance GitLab, dipakai sebagai issuer dan audience OIDC"
  type        = string
  default     = "https://gitlab-edu.itb.ac.id"
}

variable "gitlab_group" {
  description = "Path group GitLab. Kalau group di-rename, federated credential harus ikut diperbarui"
  type        = string
  default     = "IF4054-2026-T1-13523050-13523058"
}

variable "flux_image_reflector_sa" {
  description = "ServiceAccount Flux image-reflector-controller di namespace flux-system"
  type        = string
  default     = "image-reflector-controller"
}

# Dinonaktifkan bersama runner.tf
/*
variable "runner_vm_size" {
  description = "Ukuran VM runner. 2 node AKS + runner = 6 vCPU, pas dengan kuota regional"
  type        = string
  default     = "Standard_B2as_v2"
}

variable "runner_gitlab_version" {
  description = "Versi image gitlab/gitlab-runner"
  type        = string
  default     = "v19.2.1"
}

variable "runner_admin_ssh_public_key" {
  description = "Public key SSH admin VM runner (bukan rahasia). Port 22 tetap tertutup kecuali runner_ssh_allowed_cidrs diisi"
  type        = string
}

variable "runner_ssh_allowed_cidrs" {
  description = "CIDR yang boleh SSH ke VM runner untuk debugging darurat. Kosong = port 22 tertutup"
  type        = list(string)
  default     = []
}
*/

variable "loadtest_secrets" {
  description = "Secret di Key Vault dev yang boleh dibaca job load test bnpb-app"
  type        = list(string)
  default     = ["client-media-id", "client-media-secret"]
}
