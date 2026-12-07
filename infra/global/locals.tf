locals {
  org       = "tf-core"
  project   = "gallery"
  namespace = "${local.org}-${local.project}"

  github = {
    # owner    = "{GITHUB_ACCOUNT_NAME}"
    # owner_id = "{GITHUB_ACCOUNT_ID}"
    owner    = "kickscar-devops"
    owner_id = "266478071"

    # repo     = "gallery-ec2"
    # repo_id  = "0000000000"
  }

  # 같은 URL의 OIDC provider는 계정에 하나만 생성할 수 있다. 다른 프로젝트(gallery-eks 등)는 이 provider를 data source로 조회해 사용한다.
  iamoidcp = {
    name = "github-actions"

    url             = "https://token.actions.githubusercontent.com"
    client_id_list  = ["sts.amazonaws.com"]
    thumbprint_list = ["ffffffffffffffffffffffffffffffffffffffff"]
  }

  iamrole = {
    name = "github-actions"

    assume_role_policy = {
      Statement = {
        Condition = {
          aud = "sts.amazonaws.com"
          sub = [
            "repo:${local.github.owner}/*:*",                         # 이름 형식 (2026-07-15 이전 저장소)
            "repo:${local.github.owner}@${local.github.owner_id}/*:*" # 불변 형식 (이후 저장소)
          ]
        }
      }
    }

    policy_arn = data.aws_iam_policy.admin_access.arn
  }
}
