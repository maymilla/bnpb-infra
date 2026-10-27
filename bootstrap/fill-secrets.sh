set -euo pipefail

ENV_NAME="${1:?environment: dev atau prod}"
VAULT="${VAULT:-kv-bnpb-g06-${ENV_NAME}}"
FORCE="${FORCE:-false}"

rand() { openssl rand -hex 24; }

exists() {
  az keyvault secret show --vault-name "$VAULT" --name "$1" --query id -o tsv >/dev/null 2>&1
}

put() {
  local name="$1" value="$2"
  if [ "$FORCE" != "true" ] && exists "$name"; then
    echo "  tetap   $name"
    return
  fi
  az keyvault secret set --vault-name "$VAULT" --name "$name" --value "$value" --output none
  echo "  diisi   $name"
}

echo "Mengisi Key Vault $VAULT"

if [ "$FORCE" != "true" ] && exists jwt-private-key; then
  echo "  tetap   jwt-private-key"
else
  key="$(mktemp)"
  trap 'rm -f "$key"' EXIT
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$key" 2>/dev/null
  az keyvault secret set --vault-name "$VAULT" --name jwt-private-key --file "$key" --output none
  echo "  diisi   jwt-private-key (kunci RSA 2048 baru)"
fi

put mongo-root-username root
put mongo-root-password "$(rand)"
put mongo-app-username bnpb_app
put mongo-app-password "$(rand)"
put bmkg-api-key "$(rand)"
put pvmbg-token "pvmbg_v1.$(rand)"      # pvmbg-mock mewajibkan awalan pvmbg_v1.
put pvmbg-admin-token "$(rand)"         # harus berbeda dari pvmbg-token
put client-media-id media-press
put client-media-secret "$(rand)"
put client-field-id field-basarnas
put client-field-secret "$(rand)"
put client-ops-id bnpb-internal-ops
put client-ops-secret "$(rand)"

echo
echo "Selesai. Untuk melihat satu nilai (misalnya saat demo login):"
echo "  az keyvault secret show --vault-name $VAULT --name client-field-secret --query value -o tsv"
