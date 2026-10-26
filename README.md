# bnpb-infra

Infrastruktur, Kubernetes, Kyverno, dan dokumentasi desain untuk BNPB Hazard Gateway.

| Folder | Pemilik | Isi |
| --- | --- | --- |
| `cluster/` | B | Config kind dan Terraform |
| `platform/` | B | CRD Gateway API, Traefik, metrics-server, Kyverno 1.19.x |
| `gateway/` | B | `Gateway` untuk `bnpb-dev` dan `bnpb-prod` |
| `policies/` | B | `ValidatingPolicy` dan `tests/` (manifest benar dan pelanggar) |
| `charts/bnpb/` | A | Helm chart semua service, Kafka, MongoDB |

## Kontrak

| # | Keputusan | Nilai |
| --- | --- | --- |
| 1 | Path registry | |
| 2 | Tag yang dideploy | `$CI_COMMIT_SHORT_SHA` |
| 3 | Namespace | `bnpb-dev`, `bnpb-prod` |
| 4 | Pod spec wajib | non-root, read-only FS, no privilege escalation, limits, probes, HPA |
| 5 | Akses dari luar | gatewayClass `traefik` |
| 6 | Image pihak ketiga | `apache/kafka`, `mongo`, `kafka-ui` (mirror) |
| 7 | Nama Secret | |
| 8 | Runner dan kubeconfig | |
