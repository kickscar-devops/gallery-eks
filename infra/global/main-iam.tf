resource "aws_iam_role" "this" {
  name = "${local.namespace}-iamrole-${local.iamrole.name}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"

    Statement = [{
      Action = "sts:AssumeRoleWithWebIdentity"
      Effect = "Allow"

      Principal = {
        Federated = aws_iam_openid_connect_provider.this.arn
      }

      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = local.iamrole.assume_role_policy.Statement.Condition.aud
        }
        StringLike = {
          "token.actions.githubusercontent.com:sub" = local.iamrole.assume_role_policy.Statement.Condition.sub
        }
      }
    }]
  })

  tags = {
    Name = "${local.namespace}-iamrole-${local.iamrole.name}"
  }
}

resource "aws_iam_role_policy_attachment" "this" {
  role       = aws_iam_role.this.name
  policy_arn = local.iamrole.policy_arn
}
