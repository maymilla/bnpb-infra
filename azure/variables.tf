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
  default     = "Standard_B2as_v2" # 2 vCPU, 8 GiB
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
  description = "Object ID akun Entra anggota kelompok yang boleh mengisi secret (az ad signed-in-user show --query id -o tsv)"
  type        = list(string)
  default     = []
}
