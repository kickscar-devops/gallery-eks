module "workload" {
  source    = "./modules/workload"
  namespace = local.namespace
}

module "platform" {
  source    = "./modules/platform"
  namespace = local.namespace

  eks_version                 = local.infra.eks.version
  eks_subnet_ids              = [module.network.subnet["private-a"].id, module.network.subnet["private-b"].id]
  eks_access_admin_principals = local.infra.eks.access_admin_principals
}

module "network" {
  source    = "./modules/network"
  namespace = local.namespace
}
