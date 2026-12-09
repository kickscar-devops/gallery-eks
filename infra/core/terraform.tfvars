infra_eks_version = "1.36"

# kubectl로 클러스터를 관리할 IAM 주체(보통 terraform을 실행하는 본인). 계정 ID를 뺀 "user/{이름}" · "role/{이름}" 형식
# ARN의 계정 ID는 Terraform이 실행 계정으로 채운다. apply를 실행하는 주체와 관계없이 이 목록이 관리자로 고정된다
# infra_eks_access_admin_principals = ["user/{IAM_USER_NAME}"]
infra_eks_access_admin_principals = [
  "user/tf-core",
  "role/tf-core-gallery-iamrole-github-actions", # CI: infra/bootstrap-argocd가 클러스터에 Argo CD를 설치한다
]
