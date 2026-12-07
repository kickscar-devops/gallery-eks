output "eks" {
  value = {
    name     = aws_eks_cluster.this.name
    arn      = aws_eks_cluster.this.arn
    version  = aws_eks_cluster.this.version
    endpoint = aws_eks_cluster.this.endpoint

    cluster_security_group_id = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id

    node_role_arn = aws_iam_role.eks_node.arn
  }
}
