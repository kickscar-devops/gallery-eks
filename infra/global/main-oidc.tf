resource "aws_iam_openid_connect_provider" "this" {
  url             = local.iamoidcp.url
  client_id_list  = local.iamoidcp.client_id_list
  thumbprint_list = local.iamoidcp.thumbprint_list

  tags = {
    Name = "${local.namespace}-iamoidcp-${local.iamoidcp.name}"
  }
}
