locals {
  namespace = var.namespace

  ecr = {
    name = "app"

    # 같은 태그로 다른 이미지를 덮어쓰지 못하게 한다. 배포 식별자(커밋 SHA 태그)가 항상 같은 이미지를 가리킨다
    image_tag_mutability = "IMMUTABLE"
    scan_on_push         = true

    # 실습용: 이미지가 있어도 destroy로 저장소를 삭제한다
    force_delete = true

    lifecycle_policy = {
      keep_image_count = 30
    }
  }
}
