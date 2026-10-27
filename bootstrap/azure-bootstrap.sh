set -euo pipefail

LOCATION="${LOCATION:?isi LOCATION, misalnya: LOCATION=southeastasia bash azure-bootstrap.sh}"
RG="${RG:-rg-bnpb-tubes1}"
IDENTITY="${IDENTITY:-id-bnpb-gitlab}"
GITLAB_URL="${GITLAB_URL:-https://gitlab-edu.itb.ac.id}"
GITLAB_GROUP="${GITLAB_GROUP:-if4054-g06-tubes1}"   # path grup persis seperti di URL GitLab
PROJECTS="${PROJECTS:-bnpb-infra bnpb-app}"
BRANCH="${BRANCH:-main}"

log() { printf '\n==> %s\n' "$*"; }

SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
TENANT_ID="$(az account show --query tenantId -o tsv)"
log "Subscription $SUBSCRIPTION_ID, tenant $TENANT_ID"

log "Cek issuer OIDC GitLab bisa dijangkau dari internet"
curl -fsS "$GITLAB_URL/.well-known/openid-configuration" >/dev/null \
  || { echo "GAGAL: $GITLAB_URL/.well-known/openid-configuration tidak bisa dibuka dari Azure. OIDC tidak akan bekerja."; exit 1; }

log "Registrasi resource provider"
for ns in Microsoft.ContainerService Microsoft.ContainerRegistry Microsoft.Network Microsoft.Compute Microsoft.ManagedIdentity; do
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
for role in "Contributor" "Role Based Access Control Administrator"; do
  if [ -z "$(az role assignment list --assignee "$PRINCIPAL_ID" --scope "$RG_ID" --role "$role" --query '[0].id' -o tsv)" ]; then
    az role assignment create --assignee-object-id "$PRINCIPAL_ID" --assignee-principal-type ServicePrincipal \
      --role "$role" --scope "$RG_ID" -o none
  fi
done

log "Federated credential untuk branch $BRANCH"
for p in $PROJECTS; do
  name="gitlab-${p}-${BRANCH}"
  if ! az identity federated-credential show --name "$name" --identity-name "$IDENTITY" -g "$RG" >/dev/null 2>&1; then
    az identity federated-credential create --name "$name" --identity-name "$IDENTITY" -g "$RG" \
      --issuer "$GITLAB_URL" \
      --subject "project_path:${GITLAB_GROUP}/${p}:ref_type:branch:ref:${BRANCH}" \
      --audiences "$GITLAB_URL" -o none
  fi
  echo "  $name -> project_path:${GITLAB_GROUP}/${p}:ref_type:branch:ref:${BRANCH}"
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
