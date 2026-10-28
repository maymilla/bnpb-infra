#!/usr/bin/env bash
set -euo pipefail

ACR_NAME="$(bash ci/tofu.sh azure output -raw acr_name)"

grep -Ev '^\s*(#|$)' ci/mirror-images.txt | while read -r source target; do
  if az acr repository show --name "$ACR_NAME" --image "$target" --output none 2>/dev/null; then
    echo "sudah ada: $target"
  else
    echo "menyalin $source -> $ACR_NAME.azurecr.io/$target"
    az acr import --name "$ACR_NAME" --source "$source" --image "$target" --output none
  fi
done

az acr repository list --name "$ACR_NAME" --output table
