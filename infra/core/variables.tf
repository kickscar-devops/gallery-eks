variable "env" {
  type = string
}

#
# eks variables
#
variable "infra_eks_version" {
  type = string
}

variable "infra_eks_access_admin_principals" {
  type = list(string)
}
