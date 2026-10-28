#!/usr/bin/env bash
set -euo pipefail

export MSYS_NO_PATHCONV=1

: "${RUNNER_TOKEN:?isi RUNNER_TOKEN=glrt-... dari halaman New project runner}"
GITLAB_URL="${GITLAB_URL:-https://gitlab-edu.itb.ac.id}"
CONTAINER="gitlab-runner-bnpb"

docker exec "$CONTAINER" gitlab-runner register --non-interactive \
  --url "$GITLAB_URL" \
  --token "$RUNNER_TOKEN" \
  --name "bnpb-$(hostname)" \
  --executor docker \
  --docker-image alpine:3.21 \
  --docker-privileged \
  --docker-volumes /cache

docker exec "$CONTAINER" sed -i 's/^concurrent = .*/concurrent = 2/' /etc/gitlab-runner/config.toml

docker exec "$CONTAINER" gitlab-runner verify
docker exec "$CONTAINER" grep -E 'concurrent|privileged|volumes' /etc/gitlab-runner/config.toml
echo "Runner terdaftar. Cek di GitLab: halaman Runners harus menampilkan runner ini Online."