# Flux memasang aplikasi dari Git (pull-based), jadi pipeline tidak perlu akses ke cluster untuk deploy.
# OpenTofu hanya memasang Flux dan titik masuknya: GitRepository, ConfigMap cluster-vars, dan
# Kustomization bnpb yang membaca deploy/flux/. Sisanya (policy, HelmRelease, image automation) ada di Git.

resource "helm_release" "flux" {
  name             = "flux"
  namespace        = "flux-system"
  create_namespace = true
  repository       = "https://fluxcd-community.github.io/helm-charts"
  chart            = "flux2"
  version          = var.flux_chart_version
  timeout          = 600

  values = [
    file("${path.module}/values/flux.yaml"),
    # image-reflector-controller membaca tag di ACR dengan workload identity id-bnpb-flux (azure/identities.tf)
    yamlencode({
      imageReflectionController = {
        labels = { "azure.workload.identity/use" = "true" }
        serviceAccount = {
          annotations = { "azure.workload.identity/client-id" = var.flux_identity_client_id }
        }
      }
    }),
  ]
}

# Nilai yang hanya diketahui setelah azure/ di-apply. Flux menyisipkannya ke manifest lewat postBuild.substituteFrom.
resource "kubernetes_config_map_v1" "cluster_vars" {
  metadata {
    name      = "cluster-vars"
    namespace = helm_release.flux.namespace
  }

  data = merge(
    {
      INGRESS_IP       = var.ingress_ip
      ACR_LOGIN_SERVER = var.acr_login_server
      POLICY_ACTION    = var.policy_action
    },
    { for k, h in local.hostnames : "${upper(k)}_HOSTNAME" => h },
  )
}

resource "kubectl_manifest" "flux_source" {
  yaml_body = yamlencode({
    apiVersion = "source.toolkit.fluxcd.io/v1"
    kind       = "GitRepository"
    metadata = {
      name      = "bnpb-infra"
      namespace = helm_release.flux.namespace
    }
    spec = {
      interval  = "1m"
      url       = var.flux_git_url
      ref       = { branch = var.flux_git_branch }
      secretRef = { name = var.flux_git_secret }
      # Artifact hanya berisi folder yang dipakai Flux
      ignore = <<-EOT
        /*
        !/charts/
        !/deploy/
        !/policies/
        /policies/tests/
      EOT
    }
  })
}

resource "kubectl_manifest" "flux_root" {
  yaml_body = yamlencode({
    apiVersion = "kustomize.toolkit.fluxcd.io/v1"
    kind       = "Kustomization"
    metadata = {
      name      = "bnpb"
      namespace = helm_release.flux.namespace
    }
    spec = {
      interval  = "10m"
      path      = "./deploy/flux"
      prune     = true
      sourceRef = { kind = "GitRepository", name = "bnpb-infra" }
      postBuild = {
        substituteFrom = [{ kind = "ConfigMap", name = kubernetes_config_map_v1.cluster_vars.metadata[0].name }]
      }
    }
  })

  # Policy butuh CRD Kyverno, aplikasi butuh Gateway, ServiceAccount, dan SecretProviderClass
  depends_on = [
    kubectl_manifest.flux_source,
    helm_release.kyverno,
    kubectl_manifest.gateway,
    kubectl_manifest.app_service_account,
    kubectl_manifest.secret_provider_class,
  ]
}
