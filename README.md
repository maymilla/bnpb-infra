# bnpb-infra

Konfigurasi infrastruktur dan Kubernetes untuk BNPB Hazard Gateway di Azure, beserta policy Kyverno dan dokumentasi desainnya.

## Isi repo

| Folder | Isi |
| --- | --- |
| `bootstrap/` | Langkah manual satu kali untuk menyiapkan identity pipeline, login OIDC, dan mengisi Key Vault |
| `azure/` | OpenTofu: ACR, AKS, IP publik, Key Vault, identity aplikasi |
| `platform/` | OpenTofu: CRD Gateway API, Traefik, namespace (label PSA), NetworkPolicy, Gateway, engine Kyverno, Flux dan ConfigMap `cluster-vars`, ServiceAccount dan SecretProviderClass |
| `policies/` | 9 `ValidatingPolicy` Kyverno (diterapkan Flux) dan `tests/` (`kyverno test`) |
| `charts/` | Chart generik `charts/service`, serta `charts/kafka` dan `charts/mongodb` |
| `deploy/flux/` | Flux: urutan policies → apps, image automation dev, commit status GitLab |
| `deploy/apps/` | HelmRelease per service (`base/`), overlay `dev/` dan `prod/` dengan `image-tags.yaml` |
| `deploy/releases.txt`, `deploy/values/` | Dipakai oleh `ci/deploy.sh` sebagai opsi cadangan jika Flux bermasalah |
| `ci/` | Skrip pipeline |

## Arsitektur

```
 GitLab Edu ITB                                 Azure (resource group rg-bnpb-tubes1)
 ┌──────────────────────────┐   token OIDC     ┌──────────────────────────────────────────────┐
 │ runner bnpb-protected    │ ───────────────► │ id-bnpb-gitlab (Contributor + RBAC Admin RG) │
 │  bnpb-infra: OpenTofu    │                  │ id-bnpb-app-push (AcrPush saja)              │
 │    azure/ dan platform/  │                  │                                              │
 │  bnpb-app: test, build,  │                  │ ACR  <acr>.azurecr.io   ◄── push image       │
 │    push image            │                  │   │ AcrPull, tag dibaca id-bnpb-flux         │
 └──────────────────────────┘                  │   ▼                                          │
                                               │ AKS aks-bnpb (Kubernetes 1.35, Cilium)       │
 repo bnpb-infra main ◄── git pull/push ───────┼── ├─ flux-system  Flux: policy, HelmRelease  │
   (tag dev [skip ci]), commit status          │   ├─ traefik      LoadBalancer :80           │
 Internet                                      │   ├─ kyverno      9 ValidatingPolicy         │
  http://dev.<ip>.sslip.io ──► IP publik ──────┼─► ├─ bnpb-dev     Gateway, SA bnpb-app ──┐   │
                                               │   └─ bnpb-prod    Gateway, SA bnpb-app ──┼─┐ │
                                               │                     workload identity    │ │ │
                                               │ Key Vault kv-bnpb-g06-dev  ◄─────────────┘ │ │
                                               │ Key Vault kv-bnpb-g06-prod ◄───────────────┘ │
                                               └──────────────────────────────────────────────┘
```

- **Request:** `http://dev.<ip>.sslip.io/hazards` → load balancer port 80 → Traefik (entrypoint 8000) → Gateway `bnpb` di `bnpb-dev` → HTTPRoute → Service.
- **Image:** bnpb-app build → push `<acr>.azurecr.io/bnpb/<service>:<YYYYMMDD-HHMM>-<sha>` → AKS menarik dengan AcrPull.
- **Secret:** pod memakai ServiceAccount `bnpb-app` → workload identity → `id-bnpb-<env>-app` → CSI driver membaca Key Vault environment itu → file `jwt_private.pem` dan Secret Kubernetes `bnpb-secrets`.
- **Deploy (pull-based):** Flux di cluster membaca `main` bnpb-infra. Tag baru di ACR → `ImagePolicy` memilih yang terbaru → Flux meng-commit tag itu ke `deploy/apps/dev/image-tags.yaml` (`[skip ci]`) → HelmRelease dev di-upgrade. Prod: job `promote-prod` menyalin file itu ke `deploy/apps/prod/` setelah disetujui. Pipeline tidak memegang akses cluster untuk deploy.
- **Status:** setiap Kustomization Flux (`bnpb`, `policies`, `apps-dev`, `apps-prod`) muncul sebagai commit status di GitLab.

## Keputusan desain

| Keputusan | Alasan |
| --- | --- |
| AKS tier Free, Kubernetes 1.35 | Control plane gratis. 1.35 adalah versi tertinggi yang didukung Kyverno 1.19. |
| Login OIDC dengan managed identity | Tidak ada password Azure di GitLab. `id-bnpb-gitlab` hanya menerima token dari branch `main` bnpb-infra. Hak RBAC Administrator-nya dibatasi kondisi ABAC ke role tertentu, jadi tidak bisa menaikkan haknya sendiri. |
| Hak pipeline dibatasi ke satu resource group | Pipeline hanya dapat mengakses resource di group tersebut dalam subscription. |
| ACR Basic, admin user mati | Image diambil dari registry sendiri. AKS menariknya menggunakan identity, tanpa pull secret. |
| Image pihak ketiga di-mirror dengan `az acr import` | Kyverno menolak registry luar. `az acr import` tidak memakai ACR Tasks yang diblokir di langganan kredit gratis. |
| Key Vault per environment + CSI driver + workload identity | Secret tidak disimpan di git, CI variable, nilai Helm, maupun state OpenTofu. Pod dev juga tidak dapat membaca secret prod. |
| Isi Key Vault lewat `bootstrap/fill-secrets.sh` | Manusia membuat nilai acak dan mengirimkannya langsung ke Key Vault agar nilai tersebut tidak masuk ke state. |
| Traefik + Gateway API, IP publik statis, sslip.io | ingress-nginx sudah pensiun. IP statis membuat hostname tetap. sslip.io memberi DNS gratis. |
| Hanya `/hazards`, `/login`, `/refresh` yang dibuka | Endpoint dibuka seperlunya. `/health` untuk probe dan JWKS untuk client-api hanya diakses dari dalam cluster. |
| Kyverno 1.19.2, `ValidatingPolicy` | `ClusterPolicy` sudah deprecated dan dihapus di 1.20. |
| Satu policy per aturan | Setiap ketentuan dapat diuji dengan kasus penolakan tersendiri. |
| Policy hanya di namespace berlabel `bnpb.io/env` | Traefik, Kyverno, dan komponen AKS tidak ikut diperiksa. |
| Kafka dan MongoDB dikecualikan dari aturan HPA | Menambah replika komponen stateful tanpa replikasi memecah data. Keduanya StatefulSet 1 replika dengan PVC, tetap kena aturan keamanan, limit, dan probe. |
| Satu release Helm per service | Kegagalan maupun rollback dapat ditangani per service. HelmRelease Flux me-rollback release jika pod tidak Ready atau ditolak Kyverno. |
| Deploy pull-based dengan Flux | Git menjadi sumber kebenaran, sementara CI tidak memakai akses cluster untuk deploy. OpenTofu memasang Flux; Flux membaca policy, HelmRelease, dan image automation dari `deploy/flux/`. `ci/deploy.sh` tetap tersedia sebagai opsi cadangan. |
| Policy diterapkan Flux, engine Kyverno oleh OpenTofu | Policy mengikuti alur Git aplikasi. Kustomization `policies` diselesaikan sebelum `apps-dev` dan `apps-prod`, sedangkan awalan ACR serta Audit/Deny diambil dari ConfigMap `cluster-vars`. |
| Image automation hanya untuk dev | Tag `<YYYYMMDD-HHMM>-<sha>` dapat diurutkan berdasarkan waktu. Perubahan prod hanya dilakukan lewat `promote-prod`, sehingga versi yang masuk prod sudah pernah berjalan di dev. |
| Flux ke GitLab lewat HTTPS + project access token | Port 22 gitlab-edu tertutup dari luar ITB, jadi deploy key (SSH) tidak bisa dipakai dari AKS. Token bot hanya punya `read_repository` dan `write_repository`, dan selain deploy key `promote-prod`, hanya bot itu yang boleh push langsung ke `main`. |
| Pod Security Admission `restricted`, mode enforce | Menangkap capability yang tidak di-drop dan seccomp yang tidak diset, yang tidak diperiksa policy Kyverno. |
| NetworkPolicy default-deny ingress | Hanya Traefik yang bisa menjangkau pod aplikasi. Lalu lintas antar-pod dibuka per service oleh chart, seperti jaringan `app-net`/`store-net` di Compose. Ditegakkan Cilium. |
| Persetujuan prod lewat protected environment | Instance gitlab-edu berlisensi (deployment approval tersedia). Environment `prod` di-protect dengan approval wajib, dan pemicu tidak boleh menyetujui sendiri. |
| Prod memakai tag yang sama dengan dev | Versi yang dipromosikan ke prod sudah berjalan di dev dan tidak perlu di-build ulang. |

## Policy Kyverno

| Policy | Ketentuan | Berlaku untuk |
| --- | --- | --- |
| `bnpb-require-run-as-nonroot` | Tanpa akses root | Pod, Deployment, StatefulSet, Job, CronJob, termasuk initContainers |
| `bnpb-require-ro-rootfs` | Filesystem read-only | sama |
| `bnpb-disallow-privilege-escalation` | Dilarang privilege escalation | sama |
| `bnpb-require-resource-limits` | Limit CPU dan memori, request CPU (dipakai HPA) | sama |
| `bnpb-restrict-image-registries` | Image hanya dari ACR sendiri | sama |
| `bnpb-disallow-latest-tag` | Tag versi wajib, `latest` dilarang | sama |
| `bnpb-require-probes` | Liveness dan readiness | Deployment, StatefulSet |
| `bnpb-require-min-replicas` | Minimal 1 replika | Deployment, StatefulSet |
| `bnpb-require-hpa` | Autoscaling | Deployment |

Policy dapat diuji tanpa cluster dengan `bash policies/test.sh` (memerlukan Kyverno CLI 1.19.2). Jika policy atau kasus uji berubah, jalankan `python3 policies/tests/generate.py`, lalu jalankan pengujian lagi.

Di cluster, Flux menerapkan policy melalui `policies/kustomization.yaml`. Nilai `${ACR_LOGIN_SERVER}` diganti dengan awalan ACR, sementara `${POLICY_ACTION}` mengisi `validationActions`. Kedua nilai itu berasal dari ConfigMap `flux-system/cluster-vars`. File policy tetap menggunakan `Deny` agar `kyverno test` menguji penolakan.

**Mode policy:** nilai `default` untuk variabel `policy_action` di `platform/variables.tf` membuat semua policy berjalan dengan `Deny`. Untuk menggantinya, ubah nilai tersebut dan merge ke `main`. Job `platform` kemudian memperbarui `cluster-vars`, lalu Flux menerapkan policy kembali.

## Pipeline

| Stage | Job | Kapan |
| --- | --- | --- |
| validate | `validate`: `bash -n`, `tofu fmt` dan `validate`, `kyverno test`, `kubectl kustomize` folder Flux | Semua pipeline kecuali deploy manual |
| azure | `azure`, lalu `mirror-images` | Push ke `main` yang mengubah `azure/`, `platform/`, `ci/`, atau `.gitlab-ci.yml`, atau Run pipeline di `main` tanpa `IMAGE_TAG` |
| platform | `platform` | sama |
| smoke | `smoke`: Traefik, IP statis, Gateway, akses dari internet, Flux, 9 policy Kyverno, Key Vault, NetworkPolicy, metrics | sama |
| deploy-dev | Titik mundur: `ci/deploy.sh dev` lalu `ci/check-app.sh dev` | Run pipeline dengan `IMAGE_TAG` |
| deploy-prod | Titik mundur: manual, setelah `deploy-dev` | sama |

Job yang memakai OIDC (`.azure_job`) hanya berjalan di runner dengan tag `bnpb-protected`. Commit dari Flux dan `promote-prod` menyertakan `[skip ci]`. Perubahan yang hanya mengenai `deploy/` atau `policies/` diterapkan oleh Flux tanpa menjalankan apply OpenTofu.

**Rollback prod:** revert perubahan pada `deploy/apps/prod/image-tags.yaml` melalui MR. Flux akan menerapkan perubahan tersebut.

**Titik mundur tanpa Flux:** hentikan Flux untuk environment itu dulu, karena helm-controller akan mengembalikan release ke isi Git. Setelah itu jalankan **Build → Pipelines → Run pipeline** di `main` dengan `IMAGE_TAG=<tag>`.

```bash
kubectl -n flux-system patch kustomizations.kustomize.toolkit.fluxcd.io apps-dev --type merge -p '{"spec":{"suspend":true}}'
for hr in $(kubectl -n bnpb-dev get helmreleases -o name); do kubectl -n bnpb-dev patch "$hr" --type merge -p '{"spec":{"suspend":true}}'; done
```

## Menjalankan pipeline

### 1. Runner harus berada di jaringan ITB

gitlab-edu memutus request **PUT** dan **DELETE** yang berasal dari luar jaringan ITB. Hal ini sudah diuji dari Telkomsel dan Indosat; request GET dan POST tetap lolos. Runner memakai PUT untuk mengirim status akhir job, sedangkan OpenTofu memakai DELETE untuk membuka lock state. Karena itu, runner di luar ITB tetap menjalankan job, tetapi statusnya terus biru (`running`) di GitLab sampai timeout.

Jalankan pemeriksaan ini dari mesin runner. Token yang digunakan memang palsu, sehingga perintahnya tidak mengubah apa pun:

```bash
curl -sS -o /dev/null -w 'PUT %{http_code}\n'    -X PUT    https://gitlab-edu.itb.ac.id/api/v4/jobs/1
curl -sS -o /dev/null -w 'DELETE %{http_code}\n' -X DELETE https://gitlab-edu.itb.ac.id/api/v4/projects/1/terraform/state/x/lock
```

Respons `401`/`403` menandakan request mencapai GitLab. Jika hasilnya `000` atau `Connection reset`, request diblokir dan runner perlu pindah jaringan.

| Pilihan runner | Kapan dipakai |
| --- | --- |
| Laptop anggota di Wi-Fi ITB (`runner/`) | Sekarang. Satu-satunya pilihan yang sudah terbukti. |
| VM Azure (`azure/runner.tf`) | Hanya kalau tes di atas lolos dari Azure Cloud Shell. VM dibuat oleh job `azure`, jadi run pertama tetap butuh runner laptop. |

Runner instance gitlab-edu tidak bisa dipakai, karena hanya menerima tag `gitlab--duo`.

### 2. Menyiapkan runner laptop (sekali)

Docker Desktop harus sudah berjalan.

1. bnpb-infra → Settings → CI/CD → Runners → **New project runner**. Isi tag `bnpb,bnpb-protected` dan biarkan "Run untagged jobs" mati. Salin token `glrt-...`.
2. Jalankan:
   ```bash
   cd runner
   docker compose up -d
   RUNNER_TOKEN=glrt-... bash register.sh
   ```
3. Di halaman Runners, runner itu harus berstatus **Online**.

Jika laptop berganti jaringan, ulangi tes PUT. Runner tidak perlu didaftarkan lagi.

### 3. Menjalankan

1. Pastikan laptop terhubung ke Wi-Fi ITB, tes PUT/DELETE berhasil, Docker berjalan, dan laptop tidak masuk mode tidur selama sekitar 30 menit.
2. Picu pipeline dengan salah satu cara:
   - merge MR ke `main` yang mengubah `azure/`, `platform/`, `ci/`, atau `.gitlab-ci.yml`, atau
   - **Build → Pipelines → Run pipeline**, branch `main`, `IMAGE_TAG` dikosongkan.
3. Urutan job: `validate` → `azure` (pembuatan AKS sekitar 10 menit) → `mirror-images` dan `platform` → `smoke`.
4. **Run pertama:** `smoke` berhenti dengan pesan `Secret flux-system/flux-git-auth belum ada`. Buat Secret Flux (langkah 6 di "Menyiapkan dari nol"), lalu **Retry** `smoke`.
5. Setelah `smoke` berhasil, Flux memasang aplikasi tanpa job deploy. Pantau statusnya melalui commit status GitLab atau jalankan `kubectl -n flux-system get kustomizations,helmreleases -A`.

### 4. Kalau ada masalah

| Gejala | Penyebab dan tindakan |
| --- | --- |
| Job biru terus, padahal log job sudah berisi `Job succeeded`/`Job failed` | Status tidak terkirim (PUT diblokir). Cek `docker logs --tail 20 gitlab-runner-bnpb`. Kalau isinya `Submitting job to coordinator... EOF`, pindah ke Wi-Fi ITB, Cancel pipeline, lalu Run pipeline lagi. |
| Job `pending`: "no runners that match all of the job's tags" | Runner belum punya tag `bnpb-protected`. Tambahkan di halaman Runners. |
| `Error acquiring the state lock` | Ada lock tertinggal karena job terputus. Buka **Operate → Terraform states → `azure`/`platform` → Unlock**. Tombol ini lewat POST, jadi bisa dari mana saja. |
| `smoke` gagal di Flux | `kubectl -n flux-system get gitrepository,kustomizations`, lalu baca kolom MESSAGE. Biasanya penyebabnya token salah atau bot belum boleh push ke `main`. |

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
5. **Pipeline `main`** pertama: membuat semuanya, sekitar 15 menit. Pada run pertama, job `smoke` berhenti dengan pesan `Secret flux-system/flux-git-auth belum ada`. Lanjutkan ke langkah 6, lalu Retry `smoke`.
6. **Kredensial Flux** (sekali, oleh anggota yang menjadi admin AKS lewat Azure RBAC). Keduanya dibuat manual supaya tidak masuk state OpenTofu:
   - bnpb-infra → Settings → Access tokens:
     - `flux-image-automation`: role Developer, scope `read_repository` dan `write_repository`.
     - `flux-commit-status`: role Developer, scope `api`.
   - bnpb-infra → Settings → Repository → Protected branches → `main`: "Allowed to push and merge" = No one + user bot `flux-image-automation` (dan bot `promote-prod`). "Allowed to merge" = Maintainers.
   - Buat Secret di cluster:
     ```bash
     az aks get-credentials -g rg-bnpb-tubes1 -n aks-bnpb && kubelogin convert-kubeconfig -l azurecli
     read -rsp "token flux-image-automation: " GIT_TOKEN; echo
     kubectl -n flux-system create secret generic flux-git-auth \
       --from-literal=username=flux-image-automation --from-literal=password="$GIT_TOKEN"
     read -rsp "token flux-commit-status: " STATUS_TOKEN; echo
     kubectl -n flux-system create secret generic gitlab-commit-status --from-literal=token="$STATUS_TOKEN"
     unset GIT_TOKEN STATUS_TOKEN
     ```
   Kalau SSH ke gitlab-edu terbuka dari AKS, deploy key bisa dipakai sebagai gantinya. Set `TF_VAR_flux_git_url=ssh://git@gitlab-edu.itb.ac.id/IF4054-2026-T1-13523050-13523058/bnpb-infra.git`, lalu isi `flux-git-auth` dengan `identity`, `identity.pub`, dan `known_hosts`.
7. **Isi Key Vault** (anggota yang ada di `TF_VAR_secret_admin_object_ids`, di Cloud Shell):
   ```bash
   bash bootstrap/fill-secrets.sh dev
   bash bootstrap/fill-secrets.sh prod
   ```
8. **Deploy pertama** terjadi sendiri setelah chart ada di `charts/` dan pipeline bnpb-app mem-push image bertag `<YYYYMMDD-HHMM>-<sha>`. Flux mengisi tag dev, lalu `promote-prod` mengisi prod.

Kalau kuota vCPU penuh, ubah `TF_VAR_node_count` atau `TF_VAR_node_vm_size`. Kalau nama ACR atau Key Vault sudah dipakai, ubah `TF_VAR_acr_name` atau `TF_VAR_key_vault_prefix` (sesuaikan juga `VAULT` saat menjalankan `fill-secrets.sh`).

## Ketentuan chart

### Nilai `global.*`

Setiap release menerima nilai berikut. Flux mengisinya dari `deploy/apps/base/common.yaml`, overlay environment, dan `image-tags.yaml`. `ci/deploy.sh` (titik mundur) mengisinya dengan `--set-string`.

| Nilai | Contoh | Dipakai untuk |
| --- | --- | --- |
| `global.registry` | `bnpbg06tubes1.azurecr.io` | `image: {{ .Values.global.registry }}/bnpb/<service>:{{ .Values.global.imageTag }}` |
| `global.imageTag` | `20261029-1405-a1b2c3d` | Tag `<YYYYMMDD-HHMM>-<sha>` dari pipeline bnpb-app |
| `global.environment` | `dev` | Label, nama |
| `global.hostname` | `dev.20-1-2-3.sslip.io` | `HTTPRoute.spec.hostnames` |
| `global.gatewayName` | `bnpb` | `HTTPRoute.spec.parentRefs[0].name` |
| `global.serviceAccount` | `bnpb-app` | `serviceAccountName` semua pod |
| `global.secretProviderClass` | `bnpb-secrets` | Volume CSI |

Image Kafka dan MongoDB: `{{ .Values.global.registry }}/mirror/kafka:3.9.0` dan `.../mirror/mongo:7.0`. Nama image aplikasi wajib `bnpb/<nama-release>`, karena `deploy.sh` mengecek image itu ada di ACR sebelum deploy.

### Pod spec minimal supaya lolos Kyverno dan PSA restricted

```yaml
spec:
  serviceAccountName: {{ .Values.global.serviceAccount }}
  securityContext:
    runAsNonRoot: true
    runAsUser: 10001
    seccompProfile: { type: RuntimeDefault }      # PSA restricted
  containers:
    - name: app
      image: {{ .Values.global.registry }}/bnpb/client-api:{{ .Values.global.imageTag }}
      securityContext:
        readOnlyRootFilesystem: true
        allowPrivilegeEscalation: false
        capabilities: { drop: [ALL] }             # PSA restricted
      resources:
        requests: { cpu: 50m, memory: 64Mi }      # requests.cpu wajib (HPA)
        limits: { cpu: 250m, memory: 128Mi }
      livenessProbe:  { httpGet: { path: /health, port: http } }
      readinessProbe: { httpGet: { path: /health, port: http } }
```

initContainers dan Job (`kafka-init`, `mongo-init`) juga wajib non-root, read-only, tanpa privilege escalation, dengan limit dan request CPU, dan image dari ACR. Probe tidak wajib untuk keduanya.

Namespace `bnpb-*` memakai Pod Security Admission `restricted` dalam mode enforce, warn, dan audit. Pod yang melanggar ditolak, dan workload yang melanggar memunculkan peringatan (`helm`/`kubectl` menampilkan `Warning: would violate PodSecurity "restricted"`).

### NetworkPolicy

Setiap namespace `bnpb-*` punya `default-deny-ingress`, `default-deny-egress`, dan `allow-from-traefik` (dari `platform/network-policies.tf`, ditegakkan Cilium). Selain dari Traefik, setiap koneksi masuk ke pod harus dibuka NetworkPolicy di chart, mengikuti jaringan di Compose. Koneksi keluar juga dibuka per service di chart:

| Tujuan | Boleh dari |
| --- | --- |
| `mongodb` | `aggregator`, `auth-service`, Job `mongo-init` |
| `kafka` | `aggregator`, `consumer-*`, Job `kafka-init` |
| `bmkg-mock`, `pvmbg-mock` | `aggregator` |
| `aggregator` | `client-api` |
| `auth-service` | `client-api` (JWKS), Traefik (`/login`, `/refresh`) |

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: mongodb }
spec:
  podSelector: { matchLabels: { app.kubernetes.io/name: mongodb } }   # sesuaikan label chart
  policyTypes: [Ingress]
  ingress:
    - from:
        - podSelector: { matchLabels: { app.kubernetes.io/name: aggregator } }
        - podSelector: { matchLabels: { app.kubernetes.io/name: mongo-init } }
      ports: [{ port: 27017 }]
```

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

### HelmRelease, nilai per service, dan tag

```
deploy/apps/
  base/<release>.yaml       chart, dependsOn, spec.values khusus service (port, env, HTTPRoute, HPA)
  base/common.yaml          pengaturan bersama: sumber chart, rollback, global.registry/gatewayName/...
  dev/kustomization.yaml    namespace bnpb-dev, global.environment, global.hostname
  dev/image-tags.yaml       global.imageTag per service, penanda {"$imagepolicy": "flux-system:<release>:tag"}
  prod/...                  sama, namespace bnpb-prod
```

- **Urutan release** ditentukan `dependsOn`, mengikuti `depends_on` di Compose: `kafka`/`mongodb` → mock → `aggregator` → `client-api`.
- **Nilai yang berbeda antar environment** (misalnya jumlah maksimal replika HPA) ditambahkan sebagai patch di `deploy/apps/<env>/kustomization.yaml`.
- **`image-tags.yaml` sama persis di dev dan prod.** Flux hanya mengubah folder dev (`update.path`). `promote-prod` cukup menyalin `deploy/apps/dev/image-tags.yaml` ke `deploy/apps/prod/image-tags.yaml`, lalu commit dengan `[skip ci]`.
- **Service baru:** tambah `base/<release>.yaml` dan daftarkan di `base/kustomization.yaml`, tambahkan entri di kedua `image-tags.yaml`, serta `ImageRepository` dan `ImagePolicy` di `deploy/flux/images/`.

`deploy/releases.txt` dan `deploy/values/` hanya dipakai `ci/deploy.sh` (titik mundur).

### Image dari bnpb-app

bnpb-app tidak lagi memicu pipeline bnpb-infra. Pipeline `main` cukup mem-push setiap image ke `<acr>.azurecr.io/bnpb/<release>:<YYYYMMDD-HHMM>-<sha>`, lalu Flux mengambilnya. Waktu dalam tag sebaiknya diambil dari `CI_COMMIT_TIMESTAMP` (UTC), bukan jam build. Dengan begitu, menjalankan ulang pipeline commit lama tidak menghasilkan tag yang dianggap lebih baru. Hanya pipeline `main` yang boleh mem-push tag berformat ini.

Login ke ACR memakai identity `id-bnpb-app-push` (AcrPush saja): `id_tokens` dengan `aud: https://gitlab-edu.itb.ac.id`, `az login --service-principal --username $AZURE_APP_PUSH_CLIENT_ID --federated-token`, lalu `az acr login --name <acr> --expose-token` sebagai password `docker login` dengan username `00000000-0000-0000-0000-000000000000`.

## Menghapus semuanya setelah penilaian

```bash
az group delete --name rg-bnpb-tubes1 --yes
az keyvault purge --name kv-bnpb-g06-dev
az keyvault purge --name kv-bnpb-g06-prod
az keyvault purge --name kv-bnpb-g06-ops
```

Key Vault masuk soft-delete selama 7 hari, jadi perlu di-purge kalau namanya ingin dipakai lagi.
