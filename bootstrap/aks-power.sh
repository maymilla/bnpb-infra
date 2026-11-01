set -euo pipefail

ACTION="${1:?aksi: stop, start, atau status}"
RG="${RG:-rg-bnpb-tubes1}"
CLUSTER="${CLUSTER:-aks-bnpb}"

state() {
  az aks show -g "$RG" -n "$CLUSTER" --query powerState.code -o tsv
}

case "$ACTION" in
  status)
    echo "$CLUSTER: $(state)"
    ;;
  stop)
    echo "Menghentikan $CLUSTER. Node VM berhenti ditagih, PVC Kafka/Mongo dan IP publik tetap ada."
    az aks stop -g "$RG" -n "$CLUSTER"
    echo "$CLUSTER: $(state)"
    ;;
  start)
    az aks start -g "$RG" -n "$CLUSTER"
    echo "$CLUSTER: $(state)"
    echo "Flux akan me-reconcile sendiri. Cek dengan: kubectl get helmrelease -A"
    ;;
  *)
    echo "Aksi tidak dikenal: $ACTION (stop, start, atau status)"
    exit 1
    ;;
esac
