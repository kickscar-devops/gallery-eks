resource "aws_ecr_repository" "this" {
  name = "${local.namespace}-ecr-${local.ecr.name}"

  image_tag_mutability = local.ecr.image_tag_mutability
  force_delete         = local.ecr.force_delete

  image_scanning_configuration {
    scan_on_push = local.ecr.scan_on_push
  }

  tags = {
    Name = "${local.namespace}-ecr-${local.ecr.name}"
  }
}

resource "aws_ecr_lifecycle_policy" "this" {
  repository = aws_ecr_repository.this.name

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
