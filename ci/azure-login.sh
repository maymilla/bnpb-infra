#!/usr/bin/env bash
# Login ke Azure memakai token OIDC GitLab (tanpa password). Dipanggil dengan "source".
#
# Butuh:
#   GITLAB_OIDC_TOKEN      dari id_tokens di .gitlab-ci.yml
#   AZURE_CLIENT_ID, AZURE_TENANT_ID, AZURE_SUBSCRIPTION_ID   CI variable grup (hasil bootstrap)

: "${GITLAB_OIDC_TOKEN:?job harus punya id_tokens GITLAB_OIDC_TOKEN}"
: "${AZURE_CLIENT_ID:?isi CI variable AZURE_CLIENT_ID}"
: "${AZURE_TENANT_ID:?isi CI variable AZURE_TENANT_ID}"
: "${AZURE_SUBSCRIPTION_ID:?isi CI variable AZURE_SUBSCRIPTION_ID}"

# Untuk az CLI (dipakai az aks get-credentials)
az login --service-principal \
  --username "$AZURE_CLIENT_ID" \
  --tenant "$AZURE_TENANT_ID" \
  --federated-token "$GITLAB_OIDC_TOKEN" \
  --output none
az account set --subscription "$AZURE_SUBSCRIPTION_ID"

# Untuk provider azurerm di OpenTofu
export ARM_USE_OIDC=true
export ARM_OIDC_TOKEN="$GITLAB_OIDC_TOKEN"
export ARM_CLIENT_ID="$AZURE_CLIENT_ID"
export ARM_TENANT_ID="$AZURE_TENANT_ID"
export ARM_SUBSCRIPTION_ID="$AZURE_SUBSCRIPTION_ID"

echo "Login Azure sebagai $(az account show --query user.name -o tsv) di subscription $(az account show --query name -o tsv)"
