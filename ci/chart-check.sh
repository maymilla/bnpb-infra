#!/usr/bin/env bash
set -euo pipefail

KUBECONFORM_VERSION="v0.8.0"
KUBECONFORM_SHA256="9bc2bffbf71f261128533edaf912153948b7ff238f9a531ae6d34466ec287883"
TEST_REGISTRY="${TEST_REGISTRY:-bnpbtest.azurecr.io}"
BIN="${CI_PROJECT_DIR:-$PWD}/.bin"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export PATH="$BIN:$PATH"

python3 -c "import yaml" 2>/dev/null || tdnf install -y -q python3-pyyaml
command -v git >/dev/null || tdnf install -y -q git

if ! kubeconform -v 2>/dev/null | grep -q "$KUBECONFORM_VERSION"; then
  curl -fsSLo "$WORK/kc.tgz" "https://github.com/yannh/kubeconform/releases/download/${KUBECONFORM_VERSION}/kubeconform-linux-amd64.tar.gz"
  echo "${KUBECONFORM_SHA256}  $WORK/kc.tgz" | sha256sum -c - >/dev/null || { echo "Checksum kubeconform tidak cocok"; exit 1; }
  tar -xzf "$WORK/kc.tgz" -C "$BIN" kubeconform
fi

for chart in charts/*/; do
  helm lint "$chart" --set global.registry="$TEST_REGISTRY" --set global.imageTag=20260101-0000-abcdef1 --set clusterId=ci >/dev/null
done
echo "helm lint: semua chart lolos"

bash bootstrap/gen-fallback-values.sh >/dev/null
git diff --exit-code --stat -- deploy/values || { echo "deploy/values tidak sinkron dengan HelmRelease. Jalankan bash bootstrap/gen-fallback-values.sh lalu commit."; exit 1; }

for env in dev prod; do
  kubectl kustomize "deploy/apps/$env" > "$WORK/hr-$env.yaml"
done

python3 - "$WORK" "$TEST_REGISTRY" <<'EOF'
import json, os, shutil, subprocess, sys, yaml

work, registry = sys.argv[1], sys.argv[2]
resources, hpas = [], []
for env in ("dev", "prod"):
    for doc in yaml.safe_load_all(open(f"{work}/hr-{env}.yaml")):
        if not doc or doc.get("kind") != "HelmRelease":
            continue
        name = doc["metadata"]["name"]
        chart = doc["spec"]["chart"]["spec"]["chart"].lstrip("./")
        values = doc["spec"]["values"]
        values["global"]["registry"] = registry
        values["global"]["hostname"] = f"{env}.ci.sslip.io"
        values["global"].setdefault("imageTag", "20260101-0000-abcdef1")
        if str(values["global"]["imageTag"]).startswith("00000000"):
            values["global"]["imageTag"] = "20260101-0000-abcdef1"
        vf = f"{work}/values-{env}-{name}.json"
        json.dump(values, open(vf, "w"))
        cdir = f"{work}/charts/{env}-{name}"
        shutil.copytree(chart, cdir)
        cy = f"{cdir}/Chart.yaml"
        meta = yaml.safe_load(open(cy))
        meta["version"] = f"{meta['version']}+ci0123456789"
        yaml.safe_dump(meta, open(cy, "w"))
        out = subprocess.run(["helm", "template", name, cdir, "-n", f"bnpb-{env}", "-f", vf],
                             capture_output=True, text=True)
        if out.returncode:
            sys.exit(f"helm template {env}/{name} gagal:\n{out.stderr}")
        for obj in yaml.safe_load_all(out.stdout):
            if not obj:
                continue
            obj["metadata"]["namespace"] = f"bnpb-{env}"
            (hpas if obj["kind"] == "HorizontalPodAutoscaler" else resources).append(obj)

yaml.safe_dump_all(resources + hpas, open(f"{work}/rendered.yaml", "w"), sort_keys=False)
yaml.safe_dump_all(resources, open(f"{work}/resources.yaml", "w"), sort_keys=False)
yaml.safe_dump({"apiVersion": "cli.kyverno.io/v1alpha1", "kind": "Context", "metadata": {"name": "ci"},
                "spec": {"resources": hpas}}, open(f"{work}/context.yaml", "w"), sort_keys=False)
yaml.safe_dump({"apiVersion": "cli.kyverno.io/v1alpha1", "kind": "Values", "metadata": {"name": "ci"},
                "namespaceSelector": [{"name": f"bnpb-{e}", "labels": {"bnpb.io/env": e}} for e in ("dev", "prod")]},
               open(f"{work}/values.yaml", "w"), sort_keys=False)
print(f"render: {len(resources) + len(hpas)} resource dari dev + prod")
EOF

kubeconform -strict -summary -ignore-missing-schemas -kubernetes-version 1.35.0 "$WORK/rendered.yaml"

mkdir -p "$WORK/policies"
for f in policies/bnpb-*.yaml; do
  sed "s|[$][{]ACR_LOGIN_SERVER[}]|${TEST_REGISTRY}|g" "$f" > "$WORK/policies/$(basename "$f")"
done
kyverno apply "$WORK/policies" --resource "$WORK/resources.yaml" \
  --context-file "$WORK/context.yaml" --values-file "$WORK/values.yaml" --detailed-results | tee "$WORK/kyverno.txt"
grep -Eq 'pass: [0-9]+, fail: 0, warn: [0-9]+, error: 0' "$WORK/kyverno.txt" || { echo "Ada pelanggaran policy Kyverno"; exit 1; }
