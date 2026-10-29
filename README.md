# bnpb-infra

Infrastruktur, Kubernetes, Kyverno, dan dokumentasi desain untuk BNPB Hazard Gateway, di Azure.

## Isi repo

| Folder | Pemilik | Isi |
| --- | --- | --- |
| `bootstrap/` | B | Sekali jalan oleh manusia: identity pipeline dan login OIDC, pengisian Key Vault |
| `azure/` | B | OpenTofu: ACR, AKS, IP publik, Key Vault, identity aplikasi |
| `platform/` | B | OpenTofu: CRD Gateway API, Traefik, namespace, Gateway, Kyverno dan policy, ServiceAccount dan SecretProviderClass |
| `policies/` | B | 9 `ValidatingPolicy` Kyverno dan `tests/` (`kyverno test`) |
| `charts/` | A | Chart generik `charts/service`, serta `charts/kafka` dan `charts/mongodb` |
| `deploy/` | A | Urutan release (`releases.txt`) dan value per environment |
| `ci/` | B | Skrip pipeline |

## Arsitektur

```
 GitLab Edu ITB                                 Azure (resource group rg-bnpb-tubes1)
 ┌──────────────────────────┐   token OIDC     ┌──────────────────────────────────────────────┐
 │ shared runner            │ ───────────────► │ id-bnpb-gitlab (Contributor + RBAC Admin RG) │
 │  bnpb-app: test, build,  │                  │                                              │
 │    push, trigger ────────┼─► bnpb-infra     │ ACR  <acr>.azurecr.io   ◄── push image       │
 │  bnpb-infra: infra,      │    deploy        │   │ AcrPull                                  │
 │    deploy dev / prod     │                  │   ▼                                          │
 └──────────────────────────┘                  │ AKS aks-bnpb (Kubernetes 1.35)               │
                                               │   ├─ traefik    LoadBalancer :80 ◄── internet│
 Internet                                      │   ├─ kyverno    9 ValidatingPolicy           │
  http://dev.<ip>.sslip.io ──► IP publik ──────┼─► ├─ bnpb-dev   Gateway, SA bnpb-app ──┐     │
                                               │   └─ bnpb-prod  Gateway, SA bnpb-app ──┼─┐   │
                                               │                    workload identity   │ │   │
                                               │ Key Vault kv-bnpb-g06-dev  ◄───────────┘ │   │
                                               │ Key Vault kv-bnpb-g06-prod ◄─────────────┘   │
                                               └──────────────────────────────────────────────┘
```

- **Request:** `http://dev.<ip>.sslip.io/hazards` → load balancer port 80 → Traefik (entrypoint 8000) → Gateway `bnpb` di `bnpb-dev` → HTTPRoute → Service.
- **Image:** bnpb-app build → push `<acr>.azurecr.io/bnpb/<service>:<sha>` → AKS menarik dengan AcrPull.
- **Secret:** pod memakai ServiceAccount `bnpb-app` → workload identity → `id-bnpb-<env>-app` → CSI driver membaca Key Vault environment itu → file `jwt_private.pem` dan Secret Kubernetes `bnpb-secrets`.
- **Deploy:** bnpb-app memicu pipeline bnpb-infra dengan `IMAGE_TAG` → `deploy-dev` otomatis → `deploy-prod` menunggu tombol dari penyetuju.

## Keputusan desain

| Keputusan | Alasan |
| --- | --- |
| AKS tier Free, Kubernetes 1.35 | Control plane gratis. 1.35 adalah versi tertinggi yang didukung Kyverno 1.19. |
| Login OIDC dengan managed identity | Tidak ada password Azure di GitLab. `id-bnpb-gitlab` hanya menerima token dari branch `main` bnpb-infra. Hak RBAC Administrator-nya dibatasi kondisi ABAC ke role tertentu, jadi tidak bisa menaikkan haknya sendiri. |
| Hak pipeline dibatasi ke satu resource group | Pipeline tidak bisa menyentuh resource lain di subscription. |
| ACR Basic, admin user mati | Image hanya dari registry sendiri. AKS menarik lewat identity, tanpa pull secret. |
| Image pihak ketiga di-mirror dengan `az acr import` | Kyverno menolak registry luar. `az acr import` tidak memakai ACR Tasks yang diblokir di langganan kredit gratis. |
| Key Vault per environment + CSI driver + workload identity | Secret tidak pernah ada di git, CI variable, nilai Helm, atau state OpenTofu. Pod dev tidak bisa membaca secret prod. |
| Isi Key Vault lewat `bootstrap/fill-secrets.sh` | Nilai acak dibuat dan dikirim langsung ke Key Vault oleh manusia, jadi tidak tersimpan di state. |
| Traefik + Gateway API, IP publik statis, sslip.io | ingress-nginx sudah pensiun. IP statis membuat hostname tetap. sslip.io memberi DNS gratis. |
| Hanya `/hazards`, `/login`, `/refresh` yang dibuka | Prinsip "buka sesedikit mungkin". `/health` untuk probe dan JWKS untuk client-api diakses dari dalam cluster. |
| Kyverno 1.19.2, `ValidatingPolicy` | `ClusterPolicy` sudah deprecated dan dihapus di 1.20. |
| Satu policy per aturan | Setiap ketentuan punya bukti penolakannya sendiri. |
| Policy hanya di namespace berlabel `bnpb.io/env` | Traefik, Kyverno, dan komponen AKS tidak ikut diperiksa. |
| Kafka dan MongoDB dikecualikan dari aturan HPA | Menambah replika komponen stateful tanpa replikasi memecah data. Keduanya StatefulSet 1 replika dengan PVC, tetap kena aturan keamanan, limit, dan probe. |
| Satu release Helm per service | Kegagalan dan rollback per service. `--atomic` membatalkan release yang pod-nya tidak Ready atau ditolak Kyverno. |
| Persetujuan prod lewat job manual | Instance GitLab tidak berlisensi Premium. Environment `prod` di-protect, dan hanya penyetuju yang boleh menekan `deploy-prod`. |
| Prod memakai SHA yang sama dengan dev | Yang masuk prod sudah lolos di dev, tanpa build ulang. |

## Policy Kyverno

| Policy | Ketentuan | Berlaku untuk |
| --- | --- | --- |
| `bnpb-require-run-as-nonroot` | Tanpa akses root | Pod, Deployment, StatefulSet, Job, CronJob, termasuk initContainers |
| `bnpb-require-ro-rootfs` | Filesystem read-only | sama |
| `bnpb-disallow-privilege-escalation` | Dilarang privilege escalation | sama |
| `bnpb-require-resource-limits` | Limit CPU dan memori | sama |
| `bnpb-restrict-image-registries` | Image hanya dari ACR sendiri | sama |
| `bnpb-disallow-latest-tag` | Tag versi wajib, `latest` dilarang | sama |
| `bnpb-require-probes` | Liveness dan readiness | Deployment, StatefulSet |
| `bnpb-require-min-replicas` | Minimal 1 replika | Deployment, StatefulSet |
| `bnpb-require-hpa` | Autoscaling | Deployment |

Uji tanpa cluster: `bash policies/test.sh` (butuh Kyverno CLI 1.19.2). Saat ini 170 kasus lolos. Kalau policy atau kasus berubah, jalankan `python3 policies/tests/generate.py` lalu uji ulang.

**Audit ke Enforce:** ubah `default` variabel `policy_action` di `platform/variables.tf` dari `"Audit"` ke `"Deny"`, lalu commit ke `main`.

## Pipeline

| Stage | Job | Kapan |
| --- | --- | --- |
| validate | `validate`: `bash -n`, `tofu fmt` dan `validate`, `kyverno test` | Semua pipeline kecuali deploy |
| azure | `azure`, lalu `mirror-images` | Push ke `main` atau Run pipeline tanpa `IMAGE_TAG` |
| platform | `platform` | sama |
| smoke | `smoke`: Traefik, IP statis, Gateway, akses dari internet, Kyverno, Key Vault, metrics | sama |
| deploy-dev | `deploy-dev`: `ci/deploy.sh dev` lalu `ci/check-app.sh dev` | Pipeline dengan `IMAGE_TAG` |
| deploy-prod | `deploy-prod`: manual, memblokir pipeline sampai ditekan | sama, setelah `deploy-dev` |

Deploy ulang atau rollback: **Build → Pipelines → Run pipeline** di `main` dengan `IMAGE_TAG=<sha lama>`.

## Menyiapkan dari nol

1. **OIDC.** Buka `https://gitlab-edu.itb.ac.id/.well-known/openid-configuration` dari jaringan luar kampus. Harus terbuka.
2. **Bootstrap** (pemilik subscription, sekali, di Azure Cloud Shell mode Bash):
   ```bash
   bash bootstrap/azure-bootstrap.sh   # default LOCATION=eastasia
   ```
3. **CI variable grup** dari output bootstrap: `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `AZURE_RESOURCE_GROUP`, `TF_VAR_secret_admin_object_ids`. Opsional: `DOCKERHUB_USERNAME` dan `DOCKERHUB_TOKEN` (Masked) kalau `mirror-images` kena batas pull Docker Hub.
4. **GitLab:**
   - Protect `main` di bnpb-infra dan bnpb-app.
   - bnpb-infra → Settings → CI/CD → Variables → "Minimum role to use pipeline variables" = Developer.
   - bnpb-infra → Settings → CI/CD → Protected environments → `prod`, "Allowed to deploy" = penyetuju saja. Environment `prod` muncul setelah pipeline deploy pertama, atau buat di **Operate → Environments**.
5. **Pipeline `main`** pertama: membuat semuanya, sekitar 15 menit.
6. **Isi Key Vault** (anggota yang ada di `TF_VAR_secret_admin_object_ids`, di Cloud Shell):
   ```bash
   bash bootstrap/fill-secrets.sh dev
   bash bootstrap/fill-secrets.sh prod
   ```
7. **Deploy pertama** dipicu bnpb-app setelah `deploy/releases.txt` dan chart dari A siap.

Kalau kuota vCPU penuh, ubah `TF_VAR_node_count` atau `TF_VAR_node_vm_size`. Kalau nama ACR atau Key Vault sudah dipakai, ubah `TF_VAR_acr_name` atau `TF_VAR_key_vault_prefix` (sesuaikan juga `VAULT` saat menjalankan `fill-secrets.sh`).

## Kontrak untuk chart (Orang A)

### Nilai dari `ci/deploy.sh`

Setiap release menerima `--set-string`:

| Nilai | Contoh | Dipakai untuk |
| --- | --- | --- |
| `global.registry` | `bnpbg06tubes1.azurecr.io` | `image: {{ .Values.global.registry }}/bnpb/<service>:{{ .Values.global.imageTag }}` |
| `global.imageTag` | `a1b2c3d` | Tag commit SHA |
| `global.environment` | `dev` | Label, nama |
| `global.hostname` | `dev.20-1-2-3.sslip.io` | `HTTPRoute.spec.hostnames` |
| `global.gatewayName` | `bnpb` | `HTTPRoute.spec.parentRefs[0].name` |
| `global.serviceAccount` | `bnpb-app` | `serviceAccountName` semua pod |
| `global.secretProviderClass` | `bnpb-secrets` | Volume CSI |

Image Kafka dan MongoDB: `{{ .Values.global.registry }}/mirror/kafka:3.9.0` dan `.../mirror/mongo:7.0`. Nama image aplikasi wajib `bnpb/<nama-release>`, karena `deploy.sh` mengecek image itu ada di ACR sebelum deploy.

### Pod spec minimal supaya lolos Kyverno

```yaml
spec:
  serviceAccountName: {{ .Values.global.serviceAccount }}
  securityContext:
    runAsNonRoot: true
    runAsUser: 10001
  containers:
    - name: app
      image: {{ .Values.global.registry }}/bnpb/client-api:{{ .Values.global.imageTag }}
      securityContext:
        readOnlyRootFilesystem: true
        allowPrivilegeEscalation: false
      resources:
        requests: { cpu: 50m, memory: 64Mi }
        limits: { cpu: 250m, memory: 128Mi }
      livenessProbe:  { httpGet: { path: /health, port: http } }
      readinessProbe: { httpGet: { path: /health, port: http } }
```

initContainers dan Job (`kafka-init`, `mongo-init`) juga wajib non-root, read-only, tanpa privilege escalation, dengan limit, dan image dari ACR. Probe tidak wajib untuk keduanya.

### Secret dari Key Vault

Setiap pod yang butuh secret memasang volume CSI. Secret Kubernetes `bnpb-secrets` baru ada setelah ada pod yang memasangnya.

```yaml
metadata:
  labels:
    azure.workload.identity/use: "true"
spec:
  serviceAccountName: {{ .Values.global.serviceAccount }}
  volumes:
    - name: secrets
      csi:
        driver: secrets-store.csi.k8s.io
        readOnly: true
        volumeAttributes:
          secretProviderClass: {{ .Values.global.secretProviderClass }}
  containers:
    - volumeMounts:
        - name: secrets
          mountPath: /run/keys        # auth-service: JWT_PRIVATE_KEY_PATH=/run/keys/jwt_private.pem
          readOnly: true
      env:
        - name: MONGO_APP_PASSWORD
          valueFrom:
            secretKeyRef: { name: bnpb-secrets, key: MONGO_APP_PASSWORD }
```

Key yang tersedia di `bnpb-secrets`: `MONGO_ROOT_USERNAME`, `MONGO_ROOT_PASSWORD`, `MONGO_APP_USERNAME`, `MONGO_APP_PASSWORD`, `BMKG_API_KEY`, `PVMBG_TOKEN`, `PVMBG_ADMIN_TOKEN`, `CLIENT_MEDIA_ID`, `CLIENT_MEDIA_SECRET`, `CLIENT_FIELD_ID`, `CLIENT_FIELD_SECRET`, `CLIENT_OPS_ID`, `CLIENT_OPS_SECRET`. Kunci JWT hanya tersedia sebagai file `jwt_private.pem`.

### HPA harus dibuat sebelum Deployment

`bnpb-require-hpa` menolak Deployment yang belum punya HPA. Helm biasanya membuat Deployment lebih dulu, jadi HPA dijadikan hook:

```yaml
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: {{ .Release.Name }}
  annotations:
    "helm.sh/hook": pre-install,pre-upgrade
    "helm.sh/hook-delete-policy": before-hook-creation
spec:
  scaleTargetRef: { apiVersion: apps/v1, kind: Deployment, name: {{ .Release.Name }} }
```

Jangan tulis `replicas` di Deployment yang punya HPA. Kalau ditulis, setiap `helm upgrade` mengembalikan jumlah pod yang sudah dinaikkan HPA. Tanpa `replicas`, Kubernetes memakai 1, dan policy minimal 1 replika tetap lolos.

### HTTPRoute

Hanya `client-api` dan `auth-service`, dengan path persis: `/hazards` ke client-api, serta `/login` dan `/refresh` ke auth-service. `parentRefs: [{ name: {{ .Values.global.gatewayName }} }]` dan `hostnames: [{{ .Values.global.hostname }}]`.

### Urutan release

Isi `deploy/releases.txt`, satu baris `<nama-release> <path-chart>`, dari atas ke bawah. Value per release dibaca dari `deploy/values/common.yaml`, `deploy/values/<env>/common.yaml`, dan `deploy/values/<env>/<nama-release>.yaml`.

### Pemicu dari bnpb-app

Job terakhir di `.gitlab-ci.yml` bnpb-app:

```yaml
deploy:
  stage: deploy
  rules:
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH
  trigger:
    project: if4054-g06-tubes1/bnpb-infra
    branch: main
    strategy: depend
  variables:
    IMAGE_TAG: $CI_COMMIT_SHORT_SHA
```

Push ke ACR dari bnpb-app memakai OIDC yang sama: `id_tokens` dengan `aud: https://gitlab-edu.itb.ac.id`, `az login --federated-token`, lalu `az acr login --name <acr> --expose-token` sebagai password `docker login` dengan username `00000000-0000-0000-0000-000000000000`.

## Menghapus semuanya setelah penilaian

```bash
az group delete --name rg-bnpb-tubes1 --yes
az keyvault purge --name kv-bnpb-g06-dev
az keyvault purge --name kv-bnpb-g06-prod
```

Key Vault masuk soft-delete selama 7 hari, jadi perlu di-purge kalau namanya ingin dipakai lagi.
