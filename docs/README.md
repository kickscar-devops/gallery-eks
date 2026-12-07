# gallery-eks 핸즈온

Gallery 서비스를 코드로 EKS에 배포하고, CI/CD와 클라우드 네이티브 구성을 단계마다 누적하는 실습이다. 콘솔에서 리소스를 하나씩 생성하는 대신 Terraform · Git · GitHub Actions · Argo CD로 모든 변경을 진행한다.

## 선수 과정

| 과정 | 이 실습에서 사용하는 내용 |
|------|------|
| Terraform Core | 루트 · 모듈 계층 구성, S3 backend, GitHub Actions와 OIDC로 plan · apply (gallery-ec2) |
| Docker Core | Gallery 이미지 빌드(멀티 스테이지 Dockerfile) |
| Kubernetes Core | Deployment · Service · PVC · Gateway API로 Gallery 배포, ECR · EKS 입문 |

개념 설명은 Cloud Native 시리즈의 해당 섹션을 참고한다. 이 문서는 실습 절차와 확인에 집중한다.

## 단계

`main` 은 항상 직전 단계까지 완료된 상태다. 각 단계는 `main` 에서 작업 브랜치를 생성해 코드를 추가하고, PR로 검토한 뒤 병합해 배포한다. 01-base는 출발점이므로 코드를 작성하지 않고 실행만 한다.

| 문서 | 내용 | Cloud Native 참고 |
|------|------|------|
| [01-base](01-base.md) | 출발점: VPC · EKS Auto Mode 인프라, 인프라 워크플로, Gallery 첫 배포 | 관리형 클러스터, 외부 노출 |
| [02-ci](02-ci.md) | ECR과 이미지 빌드 CI, 워크플로로 인프라 배포 | 지속적 통합 |
| 03-gitops | Argo CD로 배포 | GitOps |
| 04-stateless | S3 · RDS · Secrets Manager로 무상태 전환 | 상태의 외부화 |

## 진행 방법

### 저장소 준비

GitHub Actions와 OIDC 신뢰 조건은 저장소 소유자를 확인하므로, 실습은 **본인 계정의 저장소**에서 진행한다. 둘 중 하나를 선택한다.

```bash
# ① fork: GitHub에서 Fork 후 본인 저장소를 clone
$ git clone https://github.com/{GITHUB_ACCOUNT_NAME}/gallery-eks.git

# ② 새 저장소로 push: GitHub에 빈 저장소를 생성한 뒤
$ git clone https://github.com/kickscar-devops/gallery-eks.git
$ cd gallery-eks
$ git remote set-url origin https://github.com/{GITHUB_ACCOUNT_NAME}/gallery-eks.git
$ git push origin main
```

그다음 본인 AWS 계정에 bootstrap · global을 생성하고, 저장소의 placeholder(버킷 이름, GitHub 계정, IAM 주체)를 본인 값으로 변경한다. 절차는 gallery-ec2 README의 배포 순서를 따른다.

저장소를 처음 push하면 인프라 deploy 워크플로가 실행될 수 있다. 저장소 Secret은 02-ci에서 등록하므로 이때는 인증 단계에서 실패하고 리소스는 생성되지 않는다. 자세한 내용은 [01-base](01-base.md)의 워크플로 주의 사항을 참고한다.

### 단계 진행

```bash
$ git switch main && git pull
$ git switch -c my-ci                # 단계마다 작업 브랜치를 생성한다
# … 문서를 따라 파일 작성 · 실행 …
$ git push -u origin my-ci           # PR 생성 → 검토 → 병합
```

PR을 생성하면 워크플로가 코드를 검사하고 plan을 게시한다. 병합하면 워크플로가 배포한다.

### 실패한 시도를 버리고 다시 시작

작업이 의도와 다르게 진행되면 작업 브랜치를 삭제하고 `main` 에서 다시 시작한다. CI 연습에서는 작업 브랜치를 push하고 PR을 생성해 워크플로를 실제로 실행해 본다. 실패 로그를 보고 수정해 다시 push하는 과정 자체가 연습이다. 브랜치를 삭제해도 Actions 실행 기록은 GitHub에 유지된다.

단, Git은 코드만 되돌린다. 병합 전 PR 단계에서는 plan만 실행되므로 클라우드 리소스가 생성되지 않는다. 병합 후 배포된 리소스는 각 문서의 **정리** 절차로 삭제한다.

```bash
$ git switch main
$ git branch -D my-ci                     # 로컬 브랜치 삭제
$ git push origin --delete my-ci          # 원격 브랜치 삭제 (PR은 Close)
$ git switch -c my-ci-2                   # main에서 다시 시작
```

## 과금

EKS 클러스터, NAT 게이트웨이, Auto Mode 노드(EC2), 로드밸런서는 사용하는 동안 요금이 부과된다. 단계 실습이 끝나면 각 문서의 **정리** 절차로 삭제한다.
