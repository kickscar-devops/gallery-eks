locals {
  namespace = var.namespace

  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region

  eks = {
    name = "main"

    version    = var.eks_version
    subnet_ids = var.eks_subnet_ids

    endpoint_public_access  = true
    endpoint_private_access = true

    # 표준 지원이 끝난 버전을 계속 사용할 때 부과되는 연장 지원 요금을 피한다
    upgrade_support_type = "STANDARD"

    compute_config = {
      node_pools = ["general-purpose", "system"]
    }

    # Gateway API CRD를 EKS가 설치 · 관리한다(Managed). Gateway(ALB)를 사용하려면 필요하다
    kubernetes_network_config = {
      elastic_load_balancing = {
        gateway_api_crds_managed = true
      }
    }

    access_config = {
      authentication_mode = "API"

      # 클러스터를 생성한 주체(로컬 사용자 또는 CI 역할)에게 자동으로 관리자 권한을 주지 않는다. 관리자는 아래 목록으로 지정한다
      bootstrap_cluster_creator_admin_permissions = false
    }

    access_admin = {
      principal_arns = [for p in var.eks_access_admin_principals : "arn:aws:iam::${local.account_id}:${p}"]
      policy_arn     = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
    }
  }

  iamrole = {
    eks_cluster = {
      name = "eks-cluster"

      assume_role_policy = data.aws_iam_policy_document.eks_cluster_assume_role.json
      policy_arns        = [for p in data.aws_iam_policy.eks_cluster : p.arn]
    }

    eks_node = {
      name = "eks-node"

      assume_role_policy = data.aws_iam_policy_document.eks_node_assume_role.json
      policy_arns        = [for p in data.aws_iam_policy.eks_node : p.arn]
    }
  }
}
