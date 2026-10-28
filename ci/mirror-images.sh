#!/usr/bin/env bash
set -euo pipefail

ACR_NAME="$(bash ci/tofu.sh azure output -raw acr_name)"

AUTH=()
if [ -n "${DOCKERHUB_USERNAME:-}" ] && [ -n "${DOCKERHUB_TOKEN:-}" ]; then
  AUTH=(--username "$DOCKERHUB_USERNAME" --password "$DOCKERHUB_TOKEN")
fi

grep -Ev '^\s*(#|$)' ci/mirror-images.txt | while read -r source target; do
  if az acr repository show --name "$ACR_NAME" --image "$target" --output none 2>/dev/null </dev/null; then
    echo "sudah ada: $target"
    continue
  fi
  for attempt in 1 2 3; do
    echo "menyalin $source -> $ACR_NAME.azurecr.io/$target (percobaan $attempt)"
    if az acr import --name "$ACR_NAME" --source "$source" --image "$target" "${AUTH[@]}" --output none </dev/null; then
      break
    fi
    [ "$attempt" -lt 3 ] || exit 1
    sleep $((attempt * 60))
  done
done

az acr repository list --name "$ACR_NAME" --output table
