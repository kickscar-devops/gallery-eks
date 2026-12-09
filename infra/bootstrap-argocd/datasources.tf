data "aws_eks_cluster" "this" {
  name = local.eks.name
}
