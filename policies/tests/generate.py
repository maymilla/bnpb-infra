"""Membuat manifest uji dan kyverno-test.yaml untuk semua policy bnpb.

Satu sumber kebenaran: manifest yang patuh (GOOD_POD) lalu dirusak satu aturan per kasus.
Jalankan ulang setiap kali policy atau kasus berubah:
    python3 policies/tests/generate.py
Hasilnya ditulis ke policies/tests/ dan ikut di-commit.
"""
import copy
import pathlib

import yaml

HERE = pathlib.Path(__file__).parent
REG = "${ACR_LOGIN_SERVER}"
NS = "bnpb-dev"

GOOD_CONTAINER = {
    "name": "app",
    "image": f"{REG}/bnpb/client-api:a1b2c3d",
    "securityContext": {
        "runAsNonRoot": True,
        "readOnlyRootFilesystem": True,
        "allowPrivilegeEscalation": False,
    },
    "resources": {
        "requests": {"cpu": "50m", "memory": "64Mi"},
        "limits": {"cpu": "250m", "memory": "128Mi"},
    },
    "livenessProbe": {"httpGet": {"path": "/health", "port": 8080}},
    "readinessProbe": {"httpGet": {"path": "/health", "port": 8080}},
}

GOOD_POD = {
    "securityContext": {"runAsNonRoot": True, "runAsUser": 10001},
    "containers": [GOOD_CONTAINER],
}


def deployment(name, pod=None, replicas=1, namespace=NS):
    return {
        "apiVersion": "apps/v1",
        "kind": "Deployment",
        "metadata": {"name": name, "namespace": namespace},
        "spec": {
            "replicas": replicas,
            "selector": {"matchLabels": {"app": name}},
            "template": {"metadata": {"labels": {"app": name}}, "spec": copy.deepcopy(pod or GOOD_POD)},
        },
    }


def broken(change):
    """Salinan GOOD_POD dengan satu perubahan pada container pertama atau pod."""
    pod = copy.deepcopy(GOOD_POD)
    change(pod, pod["containers"][0])
    return pod


def set_(path, value):
    def apply(pod, c):
        target = c
        for key in path[:-1]:
            target = target.setdefault(key, {})
        target[path[-1]] = value
    return apply


def delete(path):
    def apply(pod, c):
        target = c
        for key in path[:-1]:
            target = target[key]
        del target[path[-1]]
    return apply


def add_root_init(pod, c):
    init = copy.deepcopy(GOOD_CONTAINER)
    init["name"] = "init-root"
    init["securityContext"]["runAsNonRoot"] = False
    for k in ("livenessProbe", "readinessProbe"):
        init.pop(k)
    pod["initContainers"] = [init]


BAD_DEPLOYMENTS = {
    "bad-run-as-root": ("bnpb-require-run-as-nonroot", broken(set_(["securityContext", "runAsNonRoot"], False))),
    "bad-init-as-root": ("bnpb-require-run-as-nonroot", broken(add_root_init)),
    "bad-writable-rootfs": ("bnpb-require-ro-rootfs", broken(set_(["securityContext", "readOnlyRootFilesystem"], False))),
    "bad-privilege-escalation": ("bnpb-disallow-privilege-escalation", broken(set_(["securityContext", "allowPrivilegeEscalation"], True))),
    "bad-no-limits": ("bnpb-require-resource-limits", broken(delete(["resources", "limits"]))),
    "bad-no-memory-limit": ("bnpb-require-resource-limits", broken(delete(["resources", "limits", "memory"]))),
    "bad-no-cpu-request": ("bnpb-require-resource-limits", broken(delete(["resources", "requests", "cpu"]))),
    "bad-dockerhub-image": ("bnpb-restrict-image-registries", broken(set_(["image"], "docker.io/library/nginx:1.27"))),
    "bad-lookalike-registry": ("bnpb-restrict-image-registries", broken(set_(["image"], f"{REG}.evil.example/bnpb/client-api:a1b2c3d"))),
    "bad-latest-tag": ("bnpb-disallow-latest-tag", broken(set_(["image"], f"{REG}/bnpb/client-api:latest"))),
    "bad-no-tag": ("bnpb-disallow-latest-tag", broken(set_(["image"], f"{REG}/bnpb/client-api"))),
    "bad-no-liveness": ("bnpb-require-probes", broken(delete(["livenessProbe"]))),
    "bad-no-readiness": ("bnpb-require-probes", broken(delete(["readinessProbe"]))),
}

POLICIES = [
    "bnpb-require-run-as-nonroot",
    "bnpb-require-ro-rootfs",
    "bnpb-disallow-privilege-escalation",
    "bnpb-require-resource-limits",
    "bnpb-restrict-image-registries",
    "bnpb-disallow-latest-tag",
    "bnpb-require-probes",
    "bnpb-require-min-replicas",
    "bnpb-require-hpa",
]
POD_LEVEL = POLICIES[:6]


def main():
    resources = []
    results = []

    def expect(policy, kind, name, result):
        results.append({"isValidatingPolicy": True, "policy": policy, "kind": kind,
                        "resources": [name], "result": result})

    resources.append(deployment("good-app"))
    for p in POLICIES:
        expect(p, "Deployment", "good-app", "pass")

    for name, (policy, pod) in BAD_DEPLOYMENTS.items():
        resources.append(deployment(name, pod))
        for p in POLICIES:
            expect(p, "Deployment", name, "fail" if p == policy else "pass")

    resources.append(deployment("bad-zero-replicas", replicas=0))
    for p in POLICIES:
        expect(p, "Deployment", "bad-zero-replicas", "fail" if p == "bnpb-require-min-replicas" else "pass")

    resources.append(deployment("bad-no-hpa"))
    for p in POLICIES:
        expect(p, "Deployment", "bad-no-hpa", "fail" if p == "bnpb-require-hpa" else "pass")

    sts = deployment("good-mongodb")
    sts["kind"] = "StatefulSet"
    sts["spec"]["serviceName"] = "good-mongodb"
    resources.append(sts)
    for p in POLICIES[:-1]:
        expect(p, "StatefulSet", "good-mongodb", "pass")

    job = {
        "apiVersion": "batch/v1",
        "kind": "Job",
        "metadata": {"name": "good-kafka-init", "namespace": NS},
        "spec": {"template": {"spec": broken(delete(["livenessProbe"]))}},
    }
    job["spec"]["template"]["spec"]["containers"][0].pop("readinessProbe")
    job["spec"]["template"]["spec"]["restartPolicy"] = "OnFailure"
    resources.append(job)
    for p in POD_LEVEL:
        expect(p, "Job", "good-kafka-init", "pass")

    bad_job = copy.deepcopy(job)
    bad_job["metadata"]["name"] = "bad-job-as-root"
    bad_job["spec"]["template"]["spec"]["containers"][0]["securityContext"]["runAsNonRoot"] = False
    resources.append(bad_job)
    for p in POD_LEVEL:
        expect(p, "Job", "bad-job-as-root", "fail" if p == "bnpb-require-run-as-nonroot" else "pass")

    resources.append({"apiVersion": "v1", "kind": "Pod",
                      "metadata": {"name": "bad-pod-dockerhub", "namespace": NS},
                      "spec": broken(set_(["image"], "nginx:1.27"))})
    for p in POD_LEVEL:
        expect(p, "Pod", "bad-pod-dockerhub", "fail" if p == "bnpb-restrict-image-registries" else "pass")

    # Pod solver HTTP-01 buatan cert-manager (pkg/issuer/acme/http/pod.go). Harus lolos supaya sertifikat bisa terbit.
    resources.append({"apiVersion": "v1", "kind": "Pod",
                      "metadata": {"name": "good-acme-solver", "namespace": NS},
                      "spec": {
                          "securityContext": {"runAsNonRoot": True, "seccompProfile": {"type": "RuntimeDefault"}},
                          "containers": [{
                              "name": "acmesolver",
                              "image": f"{REG}/mirror/cert-manager-acmesolver:v1.21.3",
                              "securityContext": {"readOnlyRootFilesystem": True, "allowPrivilegeEscalation": False,
                                                  "capabilities": {"drop": ["ALL"]}},
                              "resources": {"requests": {"cpu": "10m", "memory": "64Mi"},
                                            "limits": {"cpu": "100m", "memory": "64Mi"}},
                          }]}})
    for p in POD_LEVEL:
        expect(p, "Pod", "good-acme-solver", "pass")

    outside = deployment("outside-traefik", broken(set_(["image"], "docker.io/traefik:v3.7.13")), namespace="traefik")
    outside["spec"]["template"]["spec"]["containers"][0]["securityContext"] = {}
    resources.append(outside)
    for p in POLICIES:
        expect(p, "Deployment", "outside-traefik", "skip")

    hpas = []
    for r in resources:
        if r["kind"] == "Deployment" and r["metadata"]["namespace"] == NS and r["metadata"]["name"] != "bad-no-hpa":
            n = r["metadata"]["name"]
            hpas.append({"apiVersion": "autoscaling/v2", "kind": "HorizontalPodAutoscaler",
                         "metadata": {"name": n, "namespace": NS},
                         "spec": {"scaleTargetRef": {"apiVersion": "apps/v1", "kind": "Deployment", "name": n},
                                  "minReplicas": 1, "maxReplicas": 2,
                                  "metrics": [{"type": "Resource", "resource": {"name": "cpu",
                                               "target": {"type": "Utilization", "averageUtilization": 70}}}]}})

    (HERE / "resources.yaml").write_text(yaml.safe_dump_all(resources, sort_keys=False))
    (HERE / "context.yaml").write_text(yaml.safe_dump({
        "apiVersion": "cli.kyverno.io/v1alpha1", "kind": "Context", "metadata": {"name": "bnpb-cluster"},
        "spec": {"resources": hpas}}, sort_keys=False))
    (HERE / "values.yaml").write_text(yaml.safe_dump({
        "apiVersion": "cli.kyverno.io/v1alpha1", "kind": "Values", "metadata": {"name": "bnpb-namespaces"},
        "namespaceSelector": [{"name": NS, "labels": {"bnpb.io/env": "dev"}},
                              {"name": "traefik", "labels": {}}]}, sort_keys=False))
    (HERE / "kyverno-test.yaml").write_text(yaml.safe_dump({
        "apiVersion": "cli.kyverno.io/v1alpha1", "kind": "Test", "metadata": {"name": "bnpb-policies"},
        "policies": [f"../{p}.yaml" for p in POLICIES],
        "resources": ["resources.yaml"],
        "context": "context.yaml",
        "variables": "values.yaml",
        "results": results}, sort_keys=False))
    print(f"{len(resources)} manifest, {len(results)} hasil yang diharapkan")


if __name__ == "__main__":
    main()
