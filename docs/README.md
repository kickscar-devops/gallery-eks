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

각 단계는 저장소 태그 하나에 대응한다. 태그는 그 단계가 **완료된 상태**이고, 다음 단계는 이전 단계의 태그에서 시작한다. `base` 는 출발점이므로 01-base는 코드를 작성하지 않고 실행만 한다.

| 문서 | 시작 태그 | 완료 태그 | 내용 | Cloud Native 참고 |
|------|------|------|------|------|
| [01-base](01-base.md) | — | `base` | 출발점: VPC · EKS Auto Mode 인프라, Gallery 첫 배포 | 관리형 클러스터, 외부 노출 |
| [02-ci](02-ci.md) | `base` | `ci` | ECR과 이미지 빌드 CI | 지속적 통합 |
| 03-gitops | `ci` | `gitops` | Argo CD로 배포 | GitOps |
| 04-stateless | `gitops` | `stateless` | S3 · RDS · Secrets Manager로 무상태 전환 | 상태의 외부화 |

## 태그 사용법

### 저장소 준비

GitHub Actions와 OIDC 신뢰 조건은 저장소 소유자를 확인하므로, 실습은 **본인 계정의 저장소**에서 진행한다. 둘 중 하나를 선택한다.

```bash
# ① fork: GitHub에서 Fork 후 본인 저장소를 clone (태그도 함께 복사된다)
$ git clone https://github.com/{GITHUB_ACCOUNT_NAME}/gallery-eks.git

# ② 새 저장소로 push: GitHub에 빈 저장소를 생성한 뒤
$ git clone https://github.com/kickscar-devops/gallery-eks.git
$ cd gallery-eks
$ git remote set-url origin https://github.com/{GITHUB_ACCOUNT_NAME}/gallery-eks.git
$ git push origin main --tags
```

그다음 본인 AWS 계정에 bootstrap · global을 생성하고, 저장소의 placeholder(버킷 이름, GitHub 계정, IAM 주체)를 본인 값으로 변경한다. 절차는 gallery-ec2 README의 배포 순서를 따른다.

### 단계 시작 · 비교

단계를 시작할 때는 시작 태그에서 작업 브랜치를 생성한다.

```bash
$ git switch -c my-ci base           # 02-ci를 base 상태에서 시작
```

문서를 따라 직접 작성하고 실행한다. 진행이 어려우면 완료 태그와 비교해 차이를 확인한다.

```bash
$ git diff base..ci --stat           # 이 단계에서 변경되는 파일 목록
$ git diff ci -- .github/ infra/     # 내 작업과 완료 상태의 차이
```

앞 단계를 진행하지 못했어도 해당 단계의 시작 태그에서 바로 시작할 수 있다. 예를 들어 03-gitops는 `ci` 에서 시작한다.

### 실패한 시도를 버리고 다시 시작

작업이 의도와 다르게 진행되면 브랜치를 삭제하고 같은 시작 태그에서 다시 시작한다. CI 연습에서는 연습 브랜치를 push하고 PR을 생성해 워크플로를 실제로 실행해 본다. 실패 로그를 보고 수정해 다시 push하는 과정 자체가 연습이다. 브랜치를 삭제해도 Actions 실행 기록은 GitHub에 유지된다.

단, Git은 코드만 되돌린다. 실패한 시도에서 생성된 클라우드 리소스는 따로 정리해야 하므로 다음 순서를 지킨다.

1. **클라우드 정리:** Terraform으로 생성한 인프라는 브랜치를 삭제하기 **전에** `terraform destroy` 한다. 코드가 있어야 state와 대조해 삭제할 수 있다. Kubernetes 리소스(Gateway · PVC)는 그보다 먼저 `kubectl delete` 한다.
2. **브랜치 정리:** 로컬과 원격 브랜치를 삭제하고, 생성한 PR은 Close한다.
3. **다시 시작:** 같은 시작 태그에서 새 브랜치를 생성한다.

```bash
$ git switch main
$ git branch -D my-ci                     # 로컬 브랜치 삭제
$ git push origin --delete my-ci          # 원격 브랜치 삭제
$ git switch -c my-ci-2 base              # 다시 시작
```

ECR 저장소는 태그 불변(IMMUTABLE)으로 설정되므로 같은 커밋 SHA 태그로 다시 push하면 거부된다. 새로 작성한 커밋이면 SHA가 달라 문제가 없다. 연습 중에 push한 이미지는 콘솔이나 lifecycle 규칙으로 삭제한다.

## 과금

EKS 클러스터, NAT 게이트웨이, Auto Mode 노드(EC2), 로드밸런서는 사용하는 동안 요금이 부과된다. 단계 실습이 끝나면 각 문서의 **정리** 절차로 삭제한다.
