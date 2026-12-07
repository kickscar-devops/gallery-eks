output "network" {
  value = module.network
}

output "platform_eks" {
  value = module.platform.eks
}

output "workload" {
  value = module.workload
}
