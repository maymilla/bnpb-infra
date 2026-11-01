#!/usr/bin/env bash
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

echo "== HTTPS (selama issuer staging sertifikat belum dipercaya, jadi curl -k)"
for ns in bnpb-dev bnpb-prod; do
  kubectl -n "$ns" wait certificates.cert-manager.io/bnpb-tls --for=condition=Ready --timeout=300s || {
    kubectl -n "$ns" describe certificates.cert-manager.io/bnpb-tls
    exit 1
  }
done
code="$(curl -sk -o /dev/null -w '%{http_code}' --retry 5 --retry-delay 5 "https://$host/")"
echo "https://$host/ -> HTTP $code"
[ "$code" = "404" ]

echo "== Flux"
for c in source kustomize helm notification image-reflector image-automation; do
  kubectl -n flux-system rollout status "deploy/$c-controller" --timeout=180s
done
git_secret="$(kubectl -n flux-system get gitrepository bnpb-infra -o jsonpath='{.spec.secretRef.name}')"
if ! kubectl -n flux-system get secret "$git_secret" >/dev/null 2>&1; then
  echo "Secret flux-system/$git_secret belum ada, Flux belum bisa membaca repo."
  echo "Buat dulu (README: Menyiapkan dari nol), lalu ulangi job ini."
  exit 1
fi
kubectl -n flux-system wait gitrepository/bnpb-infra --for=condition=Ready --timeout=180s
kubectl -n flux-system wait kustomizations.kustomize.toolkit.fluxcd.io/bnpb \
  kustomizations.kustomize.toolkit.fluxcd.io/policies --for=condition=Ready --timeout=300s
kubectl -n flux-system get gitrepository,kustomizations.kustomize.toolkit.fluxcd.io

echo "== Kyverno dan policy (diterapkan Flux)"
kubectl -n kyverno rollout status deploy/kyverno-admission-controller --timeout=180s
n="$(kubectl get validatingpolicies -o name | grep -c '/bnpb-' || true)"
echo "Policy bnpb terpasang: $n dari 9"
[ "$n" -eq 9 ]
for p in $(kubectl get validatingpolicies -o name); do
  kubectl wait "$p" --timeout=120s \
    --for=jsonpath='{.status.conditionStatus.conditions[?(@.type=="WebhookConfigured")].status}'=True
done
kubectl get validatingpolicies \
  -o custom-columns='NAME:.metadata.name,ACTION:.spec.validationActions[*]'

echo "== Key Vault (ServiceAccount dan SecretProviderClass) dan NetworkPolicy"
for ns in bnpb-dev bnpb-prod; do
  kubectl -n "$ns" get serviceaccount/bnpb-app secretproviderclass/bnpb-secrets
  kubectl -n "$ns" get networkpolicy default-deny-ingress allow-from-traefik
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
