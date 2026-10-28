#!/usr/bin/env bash
# Menjalankan OpenTofu untuk satu modul, dengan state GitLab bernama sama dengan modulnya.
#   bash ci/tofu.sh azure plan      -> state "azure"
#   bash ci/tofu.sh platform apply  -> state "platform"
set -euo pipefail

MODULE="${1:?nama modul: azure atau platform}"
shift

STATE_URL="${CI_API_V4_URL}/projects/${CI_PROJECT_ID}/terraform/state/${MODULE}"
export TF_HTTP_ADDRESS="$STATE_URL"
export TF_HTTP_LOCK_ADDRESS="$STATE_URL/lock"
export TF_HTTP_UNLOCK_ADDRESS="$STATE_URL/lock"
export TF_HTTP_LOCK_METHOD=POST
export TF_HTTP_UNLOCK_METHOD=DELETE
export TF_HTTP_USERNAME=gitlab-ci-token
export TF_HTTP_PASSWORD="$CI_JOB_TOKEN"
export TF_HTTP_RETRY_WAIT_MIN=5
export TF_IN_AUTOMATION=true
export TF_INPUT=false

exec tofu -chdir="$MODULE" "$@"
