locals {
  org         = "tf-core"
  project     = "gallery-eks"
  environment = var.env

  namespace = "${local.org}-${local.project}-${local.environment}"

  infra = {
    eks = {
      version                 = var.infra_eks_version
      access_admin_principals = var.infra_eks_access_admin_principals
    }
  }
}
