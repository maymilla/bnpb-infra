#!/usr/bin/env bash
set -euo pipefail

ENV_NAME="${1:?environment: dev atau prod}"
APP_HOST="${APP_HOST:-$(bash ci/tofu.sh platform output -json hostnames |
  python3 -c 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]])' "$ENV_NAME")}"

check() {
  local method="$1" path="$2" expected="$3" code
  code="$(curl -s -o /dev/null -w '%{http_code}' -X "$method" -H 'Content-Type: application/json' \
    ${4:+--data "$4"} --retry 5 --retry-delay 5 "http://${APP_HOST}${path}")"
  printf '%-6s %-28s HTTP %s (diharapkan %s)\n' "$method" "$path" "$code" "$expected"
  case " $expected " in *" $code "*) ;; *) return 1 ;; esac
}

check GET  "/hazards?type=SEISMIC" "401"
check POST "/login" "400 401" '{}'
check POST "/refresh" "400 401" '{}'
check GET  "/health" "404"
check GET  "/.well-known/jwks.json" "404"
check POST "/admin/outage" "404" '{}'

echo "Aplikasi $ENV_NAME bisa diakses dari luar cluster di http://${APP_HOST}/"
