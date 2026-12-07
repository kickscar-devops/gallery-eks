output "ecr" {
  value = {
    (local.ecr.name) = {
      name           = aws_ecr_repository.this.name
      arn            = aws_ecr_repository.this.arn
      repository_url = aws_ecr_repository.this.repository_url
    }
  }
}
