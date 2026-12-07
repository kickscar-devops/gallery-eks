variable "namespace" {
  type = string
}

variable "eks_version" {
  type = string
}

variable "eks_subnet_ids" {
  type = list(string)
}

# 계정 ID를 뺀 IAM 주체 경로 (예: "user/tf-core", "role/{역할 이름}")
variable "eks_access_admin_principals" {
  type = list(string)
}
