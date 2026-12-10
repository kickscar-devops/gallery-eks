# 앱마다 저장소 하나
resource "aws_ecr_repository" "this" {
  for_each = toset(local.apps)

  name = "${local.namespace}-ecr-${each.key}"

  image_tag_mutability = local.ecr.image_tag_mutability
  force_delete         = local.ecr.force_delete

  image_scanning_configuration {
    scan_on_push = local.ecr.scan_on_push
  }

  tags = {
    Name = "${local.namespace}-ecr-${each.key}"
  }
}

resource "aws_ecr_lifecycle_policy" "this" {
  for_each = aws_ecr_repository.this

  repository = each.value.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "keep last ${local.ecr.lifecycle_policy.keep_image_count} images"

      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = local.ecr.lifecycle_policy.keep_image_count
      }

      action = {
        type = "expire"
      }
    }]
  })
}
