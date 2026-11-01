#!/usr/bin/env bash
set -euo pipefail

: "${ACR_NAME:?isi CI variable ACR_NAME}"
KEEP="${KEEP:-10}"
DRY_RUN="${DRY_RUN:-false}"

if [ -n "${GITLAB_OIDC_TOKEN:-}" ]; then
  : "${AZURE_ACR_CLEANUP_CLIENT_ID:?isi CI variable AZURE_ACR_CLEANUP_CLIENT_ID}"
  : "${AZURE_TENANT_ID:?isi CI variable AZURE_TENANT_ID}"
  az login --service-principal \
    --username "$AZURE_ACR_CLEANUP_CLIENT_ID" \
    --tenant "$AZURE_TENANT_ID" \
    --federated-token "$GITLAB_OIDC_TOKEN" \
    --allow-no-subscriptions \
    --output none
fi

tags_in_use() {
  awk -v svc="$1" '/^  name: /{name=$2} /imageTag:/ && name==svc {gsub(/"/, "", $2); print $2}' \
    deploy/apps/dev/image-tags.yaml deploy/apps/prod/image-tags.yaml | sort -u
}
services="$(grep -h '^  name: ' deploy/apps/dev/image-tags.yaml | awk '{print $2}' | sort -u)"

deleted=0
for svc in $services; do
  repo="bnpb/$svc"
  in_use="$(tags_in_use "$svc")"
  tags="$(az acr repository show-tags --name "$ACR_NAME" --repository "$repo" --orderby time_desc -o tsv 2>/dev/null |
    grep -E '^[0-9]{8}-[0-9]{4}-[0-9a-f]+$' || true)"
  keep="$(printf '%s\n' "$tags" | head -n "$KEEP")"
  keep_digests="$(for t in $keep $in_use; do
    az acr repository show --name "$ACR_NAME" --image "$repo:$t" --query digest -o tsv 2>/dev/null || true
  done; az acr repository show --name "$ACR_NAME" --image "$repo:latest" --query digest -o tsv 2>/dev/null || true)"

  for tag in $tags; do
    if printf '%s\n' "$keep" "$in_use" | grep -qx "$tag"; then
      continue
    fi
    digest="$(az acr repository show --name "$ACR_NAME" --image "$repo:$tag" --query digest -o tsv)"
    if printf '%s\n' "$keep_digests" | grep -qx "$digest"; then
      echo "lewati   $repo:$tag (digest masih dipakai tag lain)"
      continue
    fi
    echo "hapus    $repo:$tag ($digest)"
    deleted=$((deleted + 1))
    [ "$DRY_RUN" = "true" ] && continue
    az acr repository update --name "$ACR_NAME" --image "$repo@$digest" \
      --write-enabled true --delete-enabled true --output none
    az acr repository delete --name "$ACR_NAME" --image "$repo@$digest" --yes --output none
    for suffix in sig att; do
      ref="sha256-${digest#sha256:}.$suffix"
      if az acr repository show --name "$ACR_NAME" --image "$repo:$ref" --output none 2>/dev/null; then
        az acr repository delete --name "$ACR_NAME" --image "$repo:$ref" --yes --output none
      fi
    done
  done
done

echo "Selesai: $deleted tag versi $([ "$DRY_RUN" = "true" ] && echo "akan dihapus (dry run)" || echo "dihapus"). Disimpan: $KEEP terbaru per repo + tag yang dipakai dev/prod."
