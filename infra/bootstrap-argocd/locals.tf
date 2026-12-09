locals {
  org         = "tf-core"
  project     = "gallery-eks"
  environment = var.env

  namespace = "${local.org}-${local.project}-${local.environment}"

  # core의 platform 계층이 생성한 클러스터 이름과 같은 규칙이다
  eks = {
    name = "${local.namespace}-eks-main"
  }

  argocd = {
    namespace  = "argocd"
    repository = "https://argoproj.github.io/argo-helm"

    # Argo CD 본체
    server = {
      name    = "argocd"
      chart   = "argo-cd"
      version = "10.20.6" # Argo CD v3.6.4
      values  = "${path.module}/values/argo-cd.yaml"
    }

    # root Application. k8s/argocd/ 의 Application들을 동기화한다. 이후 앱 · add-on 추가는 Git 변경으로 진행한다
    apps = {
      name    = "argocd-apps"
      chart   = "argocd-apps"
      version = "2.0.9"
      values  = "${path.module}/values/argocd-apps.yaml"
    }
  }
}
