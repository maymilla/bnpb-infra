set -euo pipefail

cd "$(dirname "$0")/.."

PY=python3
"$PY" -c "" 2>/dev/null || PY=python

for env in dev prod; do
  kubectl kustomize "deploy/apps/$env" | "$PY" -c '
import sys, yaml

env = sys.argv[1]
for doc in yaml.safe_load_all(sys.stdin):
    if not doc or doc.get("kind") != "HelmRelease":
        continue
    name = doc["metadata"]["name"]
    values = dict(doc["spec"].get("values") or {})
    values.pop("global", None)
    path = "deploy/values/%s/%s.yaml" % (env, name)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        yaml.safe_dump(values, f, sort_keys=False)
    print(path)
' "$env"
done
