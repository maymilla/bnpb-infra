set -euo pipefail

# eastasia: di indonesiacentral semua SKU B/D v4-v6 NotAvailableForSubscription dan kuota v7 = 0
LOCATION="${LOCATION:-eastasia}"
RG="${RG:-rg-bnpb-tubes1}"
IDENTITY="${IDENTITY:-id-bnpb-gitlab}"
GITLAB_URL="${GITLAB_URL:-https://gitlab-edu.itb.ac.id}"
GITLAB_GROUP="${GITLAB_GROUP:-IF4054-2026-T1-13523050-13523058}"
# Hanya bnpb-infra. Pipeline bnpb-app memakai identity sendiri (AcrPush saja) dari azure/
PROJECTS="${PROJECTS:-bnpb-infra}"
# Role yang boleh diberikan identity ini lewat RBAC Administrator (dipakai OpenTofu di azure/)
DELEGABLE_ROLES=(
  "AcrPull"
  "AcrPush"
  "Key Vault Secrets User"
  "Key Vault Secrets Officer"
  "Azure Kubernetes Service RBAC Cluster Admin"
  "Azure Kubernetes Service RBAC Writer"
  "Azure Kubernetes Service Cluster User Role"
  "Network Contributor"
)
BRANCH="${BRANCH:-main}"

log() { printf '\n==> %s\n' "$*"; }

SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
TENANT_ID="$(az account show --query tenantId -o tsv)"
log "Subscription $SUBSCRIPTION_ID, tenant $TENANT_ID"

log "Cek issuer OIDC GitLab bisa dijangkau dari internet"
curl -fsS "$GITLAB_URL/.well-known/openid-configuration" >/dev/null \
  || { echo "GAGAL: $GITLAB_URL/.well-known/openid-configuration tidak bisa dibuka dari Azure. OIDC tidak akan bekerja."; exit 1; }

log "Registrasi resource provider"
for ns in Microsoft.ContainerService Microsoft.ContainerRegistry Microsoft.Network Microsoft.Compute Microsoft.ManagedIdentity Microsoft.KeyVault; do
  az provider register --namespace "$ns" --wait
done

log "Resource group $RG di $LOCATION"
az group create --name "$RG" --location "$LOCATION" -o none
RG_ID="$(az group show --name "$RG" --query id -o tsv)"

log "Managed identity $IDENTITY"
az identity create --name "$IDENTITY" --resource-group "$RG" -o none
CLIENT_ID="$(az identity show -n "$IDENTITY" -g "$RG" --query clientId -o tsv)"
PRINCIPAL_ID="$(az identity show -n "$IDENTITY" -g "$RG" --query principalId -o tsv)"

log "Hak identity di $RG"
if [ -z "$(az role assignment list --assignee "$PRINCIPAL_ID" --scope "$RG_ID" --role "Contributor" --query '[0].id' -o tsv)" ]; then
  az role assignment create --assignee-object-id "$PRINCIPAL_ID" --assignee-principal-type ServicePrincipal \
    --role "Contributor" --scope "$RG_ID" -o none
fi

# RBAC Administrator dibatasi kondisi ABAC: hanya boleh memberi atau mencabut role di DELEGABLE_ROLES,
# jadi identity ini tidak bisa menaikkan haknya sendiri menjadi Owner atau User Access Administrator
role_ids=()
for r in "${DELEGABLE_ROLES[@]}"; do
  id="$(az role definition list --name "$r" --query '[0].name' -o tsv)"
  [ -n "$id" ] || { echo "GAGAL: role '$r' tidak ditemukan"; exit 1; }
  role_ids+=("$id")
done
guids="$(IFS=,; echo "${role_ids[*]}" | sed 's/,/, /g')"
CONDITION="((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${guids}})) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${guids}}))"

RBAC_ADMIN="Role Based Access Control Administrator"
existing="$(az role assignment list --assignee "$PRINCIPAL_ID" --scope "$RG_ID" --role "$RBAC_ADMIN" --query '[0].id' -o tsv)"
if [ -n "$existing" ] && [ "$(az role assignment list --assignee "$PRINCIPAL_ID" --scope "$RG_ID" --role "$RBAC_ADMIN" --query '[0].condition' -o tsv)" != "$CONDITION" ]; then
  echo "  kondisi $RBAC_ADMIN berbeda, dibuat ulang"
  az role assignment delete --ids "$existing"
  existing=""
fi
if [ -z "$existing" ]; then
  az role assignment create --assignee-object-id "$PRINCIPAL_ID" --assignee-principal-type ServicePrincipal \
    --role "$RBAC_ADMIN" --scope "$RG_ID" \
    --condition "$CONDITION" --condition-version "2.0" -o none
fi
echo "  $RBAC_ADMIN hanya untuk: ${DELEGABLE_ROLES[*]}"

log "Federated credential untuk branch $BRANCH"
for p in $PROJECTS; do
  name="gitlab-${p}-${BRANCH}"
  subject="project_path:${GITLAB_GROUP}/${p}:ref_type:branch:ref:${BRANCH}"
  current="$(az identity federated-credential show --name "$name" --identity-name "$IDENTITY" -g "$RG" --query subject -o tsv 2>/dev/null || true)"
  if [ -z "$current" ]; then
    az identity federated-credential create --name "$name" --identity-name "$IDENTITY" -g "$RG" \
      --issuer "$GITLAB_URL" --subject "$subject" --audiences "$GITLAB_URL" -o none
  elif [ "$current" != "$subject" ]; then
    # Group atau project di-rename: subject token OIDC ikut berubah
    az identity federated-credential update --name "$name" --identity-name "$IDENTITY" -g "$RG" \
      --issuer "$GITLAB_URL" --subject "$subject" --audiences "$GITLAB_URL" -o none
    echo "  diperbarui $name (sebelumnya $current)"
  fi
  echo "  $name -> project_path:${GITLAB_GROUP}/${p}:ref_type:branch:ref:${BRANCH}"
done

# Sisa dari versi lama: bnpb-app dulu memakai identity ini
for name in $(az identity federated-credential list --identity-name "$IDENTITY" -g "$RG" --query '[].name' -o tsv); do
  keep=false
  for p in $PROJECTS; do
    [ "$name" = "gitlab-${p}-${BRANCH}" ] && keep=true
  done
  if [ "$keep" = false ]; then
    az identity federated-credential delete --name "$name" --identity-name "$IDENTITY" -g "$RG" --yes
    echo "  dihapus $name"
  fi
done

ME="$(az ad signed-in-user show --query id -o tsv 2>/dev/null || echo '<object-id-akunmu>')"

cat <<EOF

==> Selesai. Masukkan variabel ini di GitLab:
    Group ${GITLAB_GROUP} -> Settings -> CI/CD -> Variables
    (bukan rahasia, cukup Visible; centang Protected supaya hanya branch terlindungi yang memakainya)

    AZURE_CLIENT_ID                  = ${CLIENT_ID}
    AZURE_TENANT_ID                  = ${TENANT_ID}
    AZURE_SUBSCRIPTION_ID            = ${SUBSCRIPTION_ID}
    AZURE_RESOURCE_GROUP             = ${RG}
    TF_VAR_secret_admin_object_ids   = ["${ME}"]

    TF_VAR_secret_admin_object_ids berisi object ID akun yang boleh mengisi Key Vault.
    Akun ini: ${ME}. Tambahkan object ID anggota lain kalau perlu:
      az ad user show --id <email-anggota> --query id -o tsv

==> Cek di project bnpb-infra -> Settings -> CI/CD -> Variables:
    "Minimum role to use pipeline variables" = Developer
    Sejak GitLab 18.0 nilai bawaannya "no one allowed". Kalau dibiarkan, IMAGE_TAG dari
    pipeline bnpb-app dan dari tombol "Run pipeline" bisa ditolak.
EOF
