locals {
  org       = "tf-core"
  project   = "gallery"
  namespace = "${local.org}-${local.project}"

  s3bucket = {
    name = "tfstate"

    # bucket = "${local.namespace}-tfstate-{UNIQUE-S3BUCKET-PREFIX}"
    bucket = "${local.namespace}-tfstate-kickscar-devops"

    versioning_configuration = {
      status = "Enabled"
    }

    public_access_block = {
      block_public_acls       = true
      block_public_policy     = true
      ignore_public_acls      = true
      restrict_public_buckets = true
    }
  }
}
