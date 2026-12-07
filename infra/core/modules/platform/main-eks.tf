resource "aws_eks_cluster" "this" {
  name = "${local.namespace}-eks-${local.eks.name}"

  version  = local.eks.version
  role_arn = aws_iam_role.eks_cluster.arn

  # Auto Mode는 VPC CNI · kube-proxy · CoreDNS를 노드에 내장하므로 기본 애드온을 설치하지 않는다
  bootstrap_self_managed_addons = false

  vpc_config {
    subnet_ids              = local.eks.subnet_ids
    endpoint_public_access  = local.eks.endpoint_public_access
    endpoint_private_access = local.eks.endpoint_private_access
  }

  access_config {
    authentication_mode                         = local.eks.access_config.authentication_mode
    bootstrap_cluster_creator_admin_permissions = local.eks.access_config.bootstrap_cluster_creator_admin_permissions
  }

  #
  # Auto Mode: compute · elastic_load_balancing · block_storage는 함께 활성화한다
  #
  compute_config {
    enabled       = true
    node_pools    = local.eks.compute_config.node_pools
    node_role_arn = aws_iam_role.eks_node.arn
  }

  kubernetes_network_config {
    elastic_load_balancing {
      enabled = true
    }
  }

  storage_config {
    block_storage {
      enabled = true
    }
  }

  upgrade_policy {
    support_type = local.eks.upgrade_support_type
  }

  tags = {
    Name = "${local.namespace}-eks-${local.eks.name}"
  }

  # 역할의 정책이 먼저 연결되어 있어야 클러스터 생성 · 삭제 중에 권한이 유지된다
  depends_on = [
    aws_iam_role_policy_attachment.eks_cluster,
    aws_iam_role_policy_attachment.eks_node,
  ]
}

#
# Gateway API CRD 관리
#   AWS provider(6.x)의 aws_eks_cluster에 아직 설정 항목이 없어 클러스터 생성 직후 AWS CLI로 한 번 설정한다
#   (aws eks update-cluster-config --kubernetes-network-config ... gatewayApi.crds.managed)
#
resource "terraform_data" "eks_gateway_api" {
  triggers_replace = [aws_eks_cluster.this.id]

  provisioner "local-exec" {
    command = <<-EOT
      set -e
      update_id=$(aws eks update-cluster-config \
        --region ${local.region} \
        --name ${aws_eks_cluster.this.name} \
        --kubernetes-network-config '{"elasticLoadBalancing":{"enabled":true,"gatewayApi":{"crds":{"managed":${local.eks.kubernetes_network_config.elastic_load_balancing.gateway_api_crds_managed}}}}}' \
        --query update.id --output text)

      while true; do
        status=$(aws eks describe-update --region ${local.region} --name ${aws_eks_cluster.this.name} --update-id $update_id --query update.status --output text)
        echo "gateway api crds: $status"
        case "$status" in
          Successful) break ;;
          Failed | Cancelled) exit 1 ;;
        esac
        sleep 15
      done
    EOT
  }
}

#
# 클러스터 관리자 (kubectl 접근)
#
resource "aws_eks_access_entry" "admin" {
  count = length(local.eks.access_admin.principal_arns)

  cluster_name  = aws_eks_cluster.this.name
  principal_arn = local.eks.access_admin.principal_arns[count.index]
}

resource "aws_eks_access_policy_association" "admin" {
  count = length(local.eks.access_admin.principal_arns)

  cluster_name  = aws_eks_cluster.this.name
  principal_arn = aws_eks_access_entry.admin[count.index].principal_arn
  policy_arn    = local.eks.access_admin.policy_arn

  access_scope {
    type = "cluster"
  }
}
