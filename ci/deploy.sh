#!/usr/bin/env bash
set -euo pipefail

ENV_NAME="${1:?environment: dev atau prod}"
: "${IMAGE_TAG:?IMAGE_TAG kosong. Pipeline ini harus dipicu bnpb-app atau dijalankan dengan IMAGE_TAG}"
: "${ACR_LOGIN_SERVER:?jalankan source ci/kubeconfig.sh dulu}"

NAMESPACE="bnpb-${ENV_NAME}"
ACR_NAME="${ACR_LOGIN_SERVER%%.*}"
APP_HOST="$(bash ci/tofu.sh platform output -json hostnames |
  python3 -c 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]])' "$ENV_NAME")"
SERVICE_ACCOUNT="$(bash ci/tofu.sh platform output -raw service_account)"
SECRET_PROVIDER_CLASS="$(bash ci/tofu.sh platform output -raw secret_provider_class)"

mapfile -t RELEASES < <(grep -Ev '^[[:space:]]*(#|$)' deploy/releases.txt)
if [ "${#RELEASES[@]}" -eq 0 ]; then
  echo "deploy/releases.txt belum berisi release. Orang A mengisinya bersama chart."
  exit 1
fi

echo "Deploy $IMAGE_TAG ke $NAMESPACE (http://$APP_HOST/), ${#RELEASES[@]} release"

for line in "${RELEASES[@]}"; do
  read -r release chart <<<"$line"
  if [ "$chart" = "charts/service" ]; then
    az acr repository show --name "$ACR_NAME" --image "bnpb/${release}:${IMAGE_TAG}" --output none ||
      { echo "Image bnpb/${release}:${IMAGE_TAG} tidak ada di ACR"; exit 1; }
  fi
done

GLOBAL_ARGS=(
  --set-string "global.registry=${ACR_LOGIN_SERVER}"
  --set-string "global.imageTag=${IMAGE_TAG}"
  --set-string "global.environment=${ENV_NAME}"
  --set-string "global.hostname=${APP_HOST}"
  --set-string "global.gatewayName=bnpb"
  --set-string "global.serviceAccount=${SERVICE_ACCOUNT}"
  --set-string "global.secretProviderClass=${SECRET_PROVIDER_CLASS}"
)

for line in "${RELEASES[@]}"; do
  read -r release chart <<<"$line"
  values=()
  for f in deploy/values/common.yaml "deploy/values/${ENV_NAME}/common.yaml" "deploy/values/${ENV_NAME}/${release}.yaml"; do
    if [ -f "$f" ]; then
      values+=(-f "$f")
    fi
  done

  echo
  echo "==> $release ($chart)"
  helm upgrade --install "$release" "$chart" \
    --namespace "$NAMESPACE" \
    "${values[@]}" "${GLOBAL_ARGS[@]}" \
    --atomic --wait --timeout 6m
done

echo
kubectl -n "$NAMESPACE" get deploy,statefulset,hpa,httproute
echo "APP_URL=http://${APP_HOST}/" > deploy.env
