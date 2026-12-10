output "ecr" {
  value = {
    for app, repo in aws_ecr_repository.this : app => {
      name           = repo.name
      arn            = repo.arn
      repository_url = repo.repository_url
    }
  }
}
