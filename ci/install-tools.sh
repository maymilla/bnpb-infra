#!/usr/bin/env bash
if ! command -v tar >/dev/null 2>&1 || ! command -v gzip >/dev/null 2>&1 || ! command -v diff >/dev/null 2>&1; then
  tdnf install -y -q tar gzip diffutils
fi

TOFU_VERSION="${TOFU_VERSION:-1.13.2}"
KUBECTL_VERSION="${KUBECTL_VERSION:-v1.35.8}"
HELM_VERSION="${HELM_VERSION:-v3.22.1}"
KYVERNO_VERSION="${KYVERNO_VERSION:-v1.19.2}"
BIN="${CI_PROJECT_DIR:-$PWD}/.bin"
mkdir -p "$BIN"
export PATH="$BIN:$PATH"

case "$(uname -m)" in
  x86_64) ARCH=amd64 KARCH=x86_64 ;;
  aarch64 | arm64) ARCH=arm64 KARCH=arm64 ;;
  *) echo "Arsitektur $(uname -m) tidak didukung"; exit 1 ;;
esac

if ! "$BIN/tofu" version 2>/dev/null | grep -q "v${TOFU_VERSION}"; then
  curl -fsSL "https://github.com/opentofu/opentofu/releases/download/v${TOFU_VERSION}/tofu_${TOFU_VERSION}_linux_${ARCH}.tar.gz" |
    tar -xz -C "$BIN" tofu
  chmod +x "$BIN/tofu"
fi

if ! "$BIN/kubectl" version --client 2>/dev/null | grep -q "$KUBECTL_VERSION"; then
  curl -fsSLo "$BIN/kubectl" "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${ARCH}/kubectl"
  chmod +x "$BIN/kubectl"
fi

if ! "$BIN/helm" version --short 2>/dev/null | grep -q "$HELM_VERSION"; then
  curl -fsSL "https://get.helm.sh/helm-${HELM_VERSION}-linux-${ARCH}.tar.gz" |
    tar -xz -C "$BIN" --strip-components=1 "linux-${ARCH}/helm"
  chmod +x "$BIN/helm"
fi

if ! "$BIN/kyverno" version 2>/dev/null | grep -q "${KYVERNO_VERSION#v}"; then
  curl -fsSL "https://github.com/kyverno/kyverno/releases/download/${KYVERNO_VERSION}/kyverno-cli_${KYVERNO_VERSION}_linux_${KARCH}.tar.gz" |
    tar -xz -C "$BIN" kyverno
  chmod +x "$BIN/kyverno"
fi

tofu version | sed -n 1p
kubectl version --client | sed -n 1p
helm version --short
kyverno version | sed -n 1p
