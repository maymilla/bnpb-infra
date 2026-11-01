set -euo pipefail

export MSYS_NO_PATHCONV=1

RG="${RG:-rg-bnpb-tubes1}"
VAULT="${VAULT:-kv-bnpb-g06-ops}"
KEY="${KEY:-cosign-bnpb}"
SIGNER="${SIGNER:-id-bnpb-app-push}"

log() { printf '\n==> %s\n' "$*"; }

VAULT_ID="$(az keyvault show --name "$VAULT" --query id -o tsv)"
ME="$(az ad signed-in-user show --query id -o tsv)"
SIGNER_ID="$(az identity show -n "$SIGNER" -g "$RG" --query principalId -o tsv)"

assigned() {
  az role assignment list --scope "$2" --role "$1" \
    --query "[?principalId=='$3'] | [0].id" -o tsv
}

log "Hak Key Vault Crypto Officer untuk akun ini di $VAULT"
if [ -z "$(assigned "Key Vault Crypto Officer" "$VAULT_ID" "$ME")" ]; then
  az role assignment create --assignee-object-id "$ME" --assignee-principal-type User \
    --role "Key Vault Crypto Officer" --scope "$VAULT_ID" -o none
  until az keyvault key list --vault-name "$VAULT" -o none 2>/dev/null; do
    echo "  menunggu role aktif"
    sleep 10
  done
fi

log "Kunci $KEY (EC P-256, hanya sign/verify, tidak bisa diekspor)"
if ! az keyvault key show --vault-name "$VAULT" --name "$KEY" -o none 2>/dev/null; then
  az keyvault key create --vault-name "$VAULT" --name "$KEY" \
    --kty EC --curve P-256 --ops sign verify -o none
fi
KEY_SCOPE="$VAULT_ID/keys/$KEY"

log "Key Vault Crypto User untuk $SIGNER, hanya pada kunci $KEY"
if [ -z "$(assigned "Key Vault Crypto User" "$KEY_SCOPE" "$SIGNER_ID")" ]; then
  az role assignment create --assignee-object-id "$SIGNER_ID" --assignee-principal-type ServicePrincipal \
    --role "Key Vault Crypto User" --scope "$KEY_SCOPE" -o none
fi

log "Public key (untuk policy Kyverno verifyImages)"
PUB="cosign-${KEY}.pub"
trap 'rm -f "$PUB"' EXIT
rm -f "$PUB"
az keyvault key download --vault-name "$VAULT" --name "$KEY" --encoding PEM --file "$PUB"
cat "$PUB"

cat <<EOF

==> Selesai. Referensi kunci untuk cosign di pipeline bnpb-app:
    COSIGN_KEY = azurekms://${VAULT}.vault.azure.net/${KEY}
EOF
