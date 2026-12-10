locals {
  org       = "tf-core"
  project   = "gallery-eks"
  namespace = "${local.org}-${local.project}"

  # 앱 목록. apps/{앱}(소스) · ECR {namespace}-ecr-{앱}(이미지) · k8s/apps/{앱}(배포)이 같은 이름으로 대응한다
  apps = ["gallery"]

  # 환경(dev · prod)이 공용으로 사용하는 리소스. 이미지는 한 번 빌드해 모든 환경에 같은 이미지를 배포한다
  ecr = {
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
