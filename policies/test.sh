#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
TEST_REGISTRY="${TEST_REGISTRY:-bnpbtest.azurecr.io}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/tests"
for f in "$ROOT"/*.yaml; do
  sed "s|[$][{]ACR_LOGIN_SERVER[}]|${TEST_REGISTRY}|g" "$f" > "$WORK/$(basename "$f")"
done
for f in "$ROOT"/tests/*.yaml; do
  sed "s|[$][{]ACR_LOGIN_SERVER[}]|${TEST_REGISTRY}|g" "$f" > "$WORK/tests/$(basename "$f")"
done

kyverno test "$WORK/tests" --detailed-results
