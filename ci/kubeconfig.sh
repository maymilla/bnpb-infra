#!/usr/bin/env bash

bash ci/tofu.sh azure init >/dev/null
out() { bash ci/tofu.sh azure output -raw "$1"; }

AKS_RG="$(out resource_group)"
AKS_NAME="$(out aks_name)"
ACR_LOGIN_SERVER="$(out acr_login_server)"
INGRESS_IP="$(out ingress_ip)"
PIP_NAME="$(out ingress_pip_name)"
export ACR_LOGIN_SERVER INGRESS_IP
export TF_VAR_ingress_ip="$INGRESS_IP"
export TF_VAR_ingress_pip_name="$PIP_NAME"
export TF_VAR_resource_group="$AKS_RG"

TENANT="$(out tenant_id)"
SA_NAME="$(out app_service_account)"
KEY_VAULTS="$(bash ci/tofu.sh azure output -json key_vaults)"
CLIENT_IDS="$(bash ci/tofu.sh azure output -json app_identity_client_ids)"
FLUX_CLIENT_ID="$(out flux_identity_client_id)"
export TF_VAR_acr_login_server="$ACR_LOGIN_SERVER"
export TF_VAR_tenant_id="$TENANT"
export TF_VAR_app_service_account="$SA_NAME"
export TF_VAR_key_vaults="$KEY_VAULTS"
export TF_VAR_app_identity_client_ids="$CLIENT_IDS"
export TF_VAR_flux_identity_client_id="$FLUX_CLIENT_ID"
export AKS_RG AKS_NAME

export KUBECONFIG="${KUBECONFIG:-$CI_PROJECT_DIR/.kube/config}"
export TF_VAR_kubeconfig_path="$KUBECONFIG"
mkdir -p "$(dirname "$KUBECONFIG")"
# Tanpa --admin: local account AKS dimatikan, akses lewat Entra ID + Azure RBAC.
# kubelogin memakai sesi az login (OIDC) job ini, jadi tokennya berumur pendek dan tidak disimpan.
az aks get-credentials --resource-group "$AKS_RG" --name "$AKS_NAME" \
  --file "$KUBECONFIG" --overwrite-existing --output none
kubelogin convert-kubeconfig -l azurecli --kubeconfig "$KUBECONFIG"
chmod 600 "$KUBECONFIG"

echo "Cluster $AKS_NAME, IP ingress $INGRESS_IP, registry $ACR_LOGIN_SERVER"
