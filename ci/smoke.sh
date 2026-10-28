#!/usr/bin/env bash
# Pemeriksaan setelah apply infrastruktur. Butuh "source ci/kubeconfig.sh" sebelumnya.
set -euo pipefail

echo "== Node"
kubectl get nodes -o wide

echo "== Traefik dan Gateway"
kubectl -n traefik rollout status deploy/traefik --timeout=180s
kubectl get gatewayclass traefik
for ns in bnpb-dev bnpb-prod; do
  kubectl -n "$ns" wait --for=condition=Programmed gateway/bnpb --timeout=180s
done
kubectl get ns -l app.kubernetes.io/part-of=bnpb-hazard-gateway --show-labels

echo "== Load balancer memakai IP statis dari modul azure/"
lb_ip=""
for _ in $(seq 1 30); do
  lb_ip="$(kubectl -n traefik get svc traefik -o jsonpath='{.status.loadBalancer.ingress[0].ip}')"
  [ "$lb_ip" = "$INGRESS_IP" ] && break
  sleep 10
done
echo "IP load balancer: ${lb_ip:-belum ada}, yang diharapkan: $INGRESS_IP"
[ "$lb_ip" = "$INGRESS_IP" ]

echo "== Akses dari internet (shared runner ada di luar cluster)"
host="dev.$(echo "$INGRESS_IP" | tr . -).sslip.io"
code="$(curl -s -o /dev/null -w '%{http_code}' --retry 5 --retry-delay 5 "http://$host/")"
echo "http://$host/ -> HTTP $code (404 dari Traefik: belum ada atau tidak ada route untuk path ini)"
[ "$code" = "404" ]

echo "== Kyverno dan policy"
kubectl -n kyverno rollout status deploy/kyverno-admission-controller --timeout=180s
for p in $(kubectl get validatingpolicies -o name); do
  kubectl wait "$p" --timeout=120s \
    --for=jsonpath='{.status.conditionStatus.conditions[?(@.type=="WebhookConfigured")].status}'=True
done
kubectl get validatingpolicies \
  -o custom-columns='NAME:.metadata.name,ACTION:.spec.validationActions[*]'

echo "== Key Vault (ServiceAccount dan SecretProviderClass)"
for ns in bnpb-dev bnpb-prod; do
  kubectl -n "$ns" get serviceaccount/bnpb-app secretproviderclass/bnpb-secrets
done

echo "== metrics-server bawaan AKS (dipakai HPA)"
for _ in $(seq 1 12); do
  if kubectl top nodes; then
    exit 0
  fi
  sleep 10
done
echo "metrics-server belum mengembalikan metrik"
exit 1
