# gallery-eks

Gallery 서비스를 Amazon EKS에서 운영하는 저장소다. 인프라는 Terraform, 이미지 빌드는 GitHub Actions, 클러스터 안의 배포는 Argo CD가 담당한다. 모든 변경은 작업 브랜치 → PR → 병합으로 반영한다. 같은 서비스를 EC2 Auto Scaling Group으로 배포하는 구성은 `gallery-ec2` 저장소다.

> 단계적으로 구성 중이다. 아래 **진행 상황**에 표시된 부분까지 main에 반영되어 있다.

---

## 진행 상황

| 단계 | 내용 | 상태 |
|------|------|------|
| 01-base | `infra/core`(VPC · EKS Auto Mode), 공용 `infra/bootstrap` · `infra/global`, 인프라 review · deploy 워크플로 | 완료 |
| 02-ci | `infra/shared`(앱별 ECR), `apps/gallery` 소스, 이미지 빌드 워크플로 | 완료 |
| 03-gitops | `infra/bootstrap-argocd`(Argo CD + root Application), `k8s/argocd` · `k8s/apps/gallery`, 일시 중지 규칙 | 진행 중 (ECR 이미지 교체 · CI → CD 연결 예정) |
| 04-observability | 메트릭 · 대시보드 · 알림 · 로그 · 이벤트 · 추적 add-on (`k8s/addons/`) | 예정 |
| 05-stateless | S3 · RDS · Secrets Manager로 무상태 전환 | 예정 |

---

## 1. 프로젝트 구조

```text
gallery-eks/
├── .github/workflows/
│   ├── infra.core.review.yml      PR: core · bootstrap-argocd 검사와 dev · prod plan
│   ├── infra.core.deploy.yml      병합: dev(core → bootstrap-argocd) → 승인 → prod
│   ├── infra.shared.review.yml    PR: shared 검사와 plan
│   ├── infra.shared.deploy.yml    병합: shared apply
│   └── app.build.yml              apps/** 변경: 앱마다 이미지 빌드, 병합 후 ECR push
├── apps/
│   └── gallery/                   Gallery 소스(Spring Boot) + Dockerfile
├── k8s/
│   ├── argocd/                    Application 정의 (root Application이 동기화)
│   │   └── gallery.yaml
│   └── apps/
│       └── gallery/               Gallery 매니페스트 (Kubernetes Core 최종본의 EKS 변형)
├── infra/
│   ├── bootstrap/                 ① state 버킷          (gallery-ec2와 공용, 로컬 apply)
│   ├── global/                    ② GitHub Actions 역할 (gallery-ec2와 공용, 로컬 apply)
│   ├── shared/                    ③ 환경 공용: 앱별 ECR
│   ├── core/                      ④ 환경별: VPC · EKS
│   │   └── modules/
│   │       ├── network/           VPC · 서브넷 · NAT 게이트웨이
│   │       └── platform/          EKS 클러스터 · IAM 역할 · access entry
│   └── bootstrap-argocd/          ⑤ 환경별: Argo CD + root Application (core 다음)
└── tools/
    └── fmt.sh                     infra 전체 코드 정렬(terraform fmt)
```

### Terraform 루트

| 루트 | 생성하는 리소스 | state 위치 (버킷) | 배포 |
|------|------|------|------|
| `bootstrap` | state 버킷 | 로컬 파일 `infra/bootstrap/terraform.tfstate` | 로컬 |
| `global` | GitHub OIDC 공급자, CI 역할 `tf-core-gallery-iamrole-github-actions` | `global/terraform.tfstate` | 로컬 |
| `shared` | ECR `tf-core-gallery-eks-ecr-{앱}` | `eks/shared/terraform.tfstate` | shared 워크플로 |
| `core` | VPC, EKS 클러스터 `tf-core-gallery-eks-{env}-eks-main` | `eks/core/{env}/terraform.tfstate` | core 워크플로 |
| `bootstrap-argocd` | Argo CD(차트 `argo-cd` 10.20.6), root Application(차트 `argocd-apps` 2.0.9) | `eks/bootstrap-argocd/{env}/terraform.tfstate` | core 워크플로 (core 다음 단계) |

- `bootstrap` · `global` 은 `gallery-ec2` 와 같은 코드이고 두 저장소가 함께 사용한다. 한 번만 생성하고 어느 한쪽 저장소에서 관리한다.
- `shared` 는 환경(dev · prod)이 함께 사용한다. 이미지는 한 번 빌드해 모든 환경에 같은 이미지를 배포한다.
- `bootstrap-argocd` 를 `core` 와 분리한 이유는 helm provider가 클러스터 주소와 인증 정보로 설정되기 때문이다. 클러스터가 생성된 뒤에 실행되는 별도 루트라서 첫 apply와 destroy에서 순서 문제가 발생하지 않는다.

### core: network · platform

`infra/core` 의 구성 방식(루트 · 모듈 · 파일 이름 · 변수 전달)은 `gallery-ec2` 와 같다. network의 출력(사설 서브넷)을 platform이 입력으로 사용한다.

| 모듈 | 생성하는 리소스 | gallery-ec2와 다른 점 |
|------|------|------|
| `network` | VPC, 공용 서브넷 2 · 사설 서브넷 2, 인터넷 게이트웨이, NAT 게이트웨이 1 | RDS용 사설 서브넷이 없다. 서브넷에 로드밸런서용 태그가 있다 |
| `platform` | EKS 클러스터(Auto Mode), 클러스터 역할, 노드 역할, 관리자 access entry | ALB · RDS · S3 대신 EKS가 있다 |

| 서브넷 | 태그 | 사용처 |
|------|------|------|
| 공용 `public-a` · `public-b` | `kubernetes.io/role/elb = 1` | 인터넷용 로드밸런서 |
| 사설 `private-a` · `private-b` | `kubernetes.io/role/internal-elb = 1` | 내부용 로드밸런서 |

EKS Auto Mode가 노드 · 로드밸런서 · EBS 볼륨을 관리하므로 노드 그룹, AWS Load Balancer Controller, EBS CSI 드라이버를 설치하지 않는다.

| 설정 | 값 | 이유 |
|------|------|------|
| `node_pools` | `general-purpose`, `system` | Auto Mode 기본 노드 풀 |
| `bootstrap_self_managed_addons` | `false` | VPC CNI · kube-proxy · CoreDNS가 Auto Mode 노드에 내장되어 있다 |
| `upgrade_policy.support_type` | `STANDARD` | 표준 지원이 끝난 버전에 연장 지원 요금이 부과되지 않는다 |
| `bootstrap_cluster_creator_admin_permissions` | `false` | 생성한 주체가 아니라 `infra_eks_access_admin_principals` 목록이 관리자가 된다 |
| Gateway API CRD 관리 | Managed | EKS가 Gateway API CRD를 설치 · 관리한다. Gallery의 Gateway(ALB)에 필요하다 |

Gateway API CRD 관리는 AWS provider(6.x)의 `aws_eks_cluster` 에 아직 설정 항목이 없다. `terraform_data.eks_gateway_api` 가 클러스터 생성 직후 AWS CLI(`aws eks update-cluster-config`)로 한 번 설정하므로, apply를 실행하는 곳(로컬 · GitHub Actions)에 AWS CLI가 있어야 한다.

### k8s: Argo CD 구성

```mermaid
flowchart LR
  BA["infra/bootstrap-argocd<br>Argo CD + root"] -->|root| AR["k8s/argocd/<br>Application 정의"]
  AR -->|gallery.yaml| GA["k8s/apps/gallery/<br>Gallery 워크로드"]
```

- Terraform은 Argo CD와 root Application까지만 설치한다. 그 이후 클러스터 안의 구성은 Git이 기준이다.
- root Application은 `k8s/argocd/` 를 동기화하고, 그 안의 Application 정의가 각자 자기 경로를 동기화한다(app of apps).
- 앱 · add-on 추가는 `k8s/argocd/` 에 Application 파일을 추가하는 PR이다. Terraform 변경이 필요 없다.
- 이름이 `.disabled.yaml` 로 끝나는 Application 정의는 동기화하지 않는다. `git mv gallery.yaml gallery.disabled.yaml` PR로 앱을 일시 중지하고, 되돌리는 PR로 재개한다. 중지하면 EBS 볼륨도 삭제되므로 데이터가 유지되지 않는다.
- root와 gallery 모두 `prune` · `selfHeal` 자동 동기화와 finalizer를 사용한다. root는 자식이 0개인 상태도 동기화하도록 `allowEmpty: true` 를 설정한다.

### 매니페스트 (`k8s/apps/gallery/`)

Kubernetes Core 최종 Gallery(`10/05/gallery`)의 EKS 변형이다. 아직 RDS · S3를 사용하지 않으므로 DB는 클러스터 안 MariaDB, 업로드 파일은 EBS 볼륨에 저장한다.

| 파일 | 내용 |
|------|------|
| `namespace.yaml` · `storageclass.yaml` | Namespace `gallery`, StorageClass `ebs` (기본, gp3, 암호화) |
| `db-secret.yaml` · `db-pvc.yaml` · `db-deploy.yaml` · `db-service.yaml` | MariaDB |
| `app-cm.yaml` · `app-pvc.yaml` · `app-deploy.yaml` · `app-service.yaml` · `app-pdb.yaml` | Gallery 앱 |
| `app-gateway.yaml` · `httproute.yaml` | GatewayClass `alb` · LoadBalancerConfiguration(internet-facing) · Gateway · HTTPRoute |

> ⚠️ `db-secret.yaml` 의 비밀번호는 실습용 값이다. 실제 서비스에서는 Git에 Secret을 두지 않는다. 05-stateless에서 Secrets Manager로 이전한다.
>
> ⚠️ 업로드 볼륨(`app-uploads`)은 EBS(`ReadWriteOnce`)라서 한 노드에만 연결된다. app Pod 2개가 다른 노드에 배치되면 두 번째 Pod는 볼륨을 연결하지 못한다.

### 앱 추가 규칙

앱 하나는 다음 다섯 곳에 같은 이름으로 대응한다.

| 위치 | 예 (`gallery`) |
|------|------|
| 소스 | `apps/gallery/` |
| ECR | `infra/shared/locals.tf` 의 `apps` → `tf-core-gallery-eks-ecr-gallery` |
| 빌드 | `.github/workflows/app.build.yml` 의 `matrix.apps` |
| 매니페스트 | `k8s/apps/gallery/` |
| Application | `k8s/argocd/gallery.yaml` |

---

## 2. 배포

> **과금:** EKS 클러스터, NAT 게이트웨이, Auto Mode 노드(EC2), ALB, EBS 볼륨은 사용하는 동안 요금이 부과된다. 실습이 끝나면 **정리** 절차로 삭제한다.

### 준비

| 항목 | 내용 |
|------|------|
| ① bootstrap · ② global | `gallery-ec2` 에서 이미 생성했으면 건너뛴다. 처음이면 `gallery-ec2` README의 순서대로 로컬에서 apply한다 |
| state 버킷 이름 | 각 루트 `providers.tf` 의 `backend "s3"` 의 `bucket` 을 본인 버킷(`tf-core-gallery-tfstate-{UNIQUE-S3BUCKET-PREFIX}`)으로 변경한다 |
| 클러스터 관리자 | `infra/core/terraform.tfvars` 의 `infra_eks_access_admin_principals` 에 kubectl을 사용할 IAM 주체(`user/{IAM_USER_NAME}`)와 CI 역할을 지정한다 |
| Argo CD 소스 | `infra/bootstrap-argocd/values/argocd-apps.yaml` 과 `k8s/argocd/*.yaml` 의 `repoURL` 을 본인 저장소 주소로 변경한다 |
| 저장소 Secret | `AWS_IAMROLE_ARN`: global이 생성한 CI 역할의 ARN |
| 저장소 환경 | `dev`, `prod`. prod에 승인자(Required reviewers)를 지정하면 prod 배포 전에 승인을 요구한다 |
| 저장소 설정 | CI → CD 연결(03-gitops 파트 4)부터 Actions가 PR을 생성하도록 허용한다 |

```bash
$ gh secret set AWS_IAMROLE_ARN --body "$(aws iam get-role --role-name tf-core-gallery-iamrole-github-actions --query Role.Arn --output text)"
```

### 변경 흐름

| 변경 대상 | PR에서 | 병합 후 |
|------|------|------|
| `infra/shared/**` | 검사 · plan 코멘트 | shared apply |
| `infra/core/**` · `infra/bootstrap-argocd/**` | 검사 · dev · prod plan 코멘트 (클러스터가 있는 환경만 Argo CD plan) | dev: core → bootstrap-argocd apply, 승인 후 prod |
| `apps/**` | 이미지 빌드 검증 | 이미지 빌드 · ECR push (태그: 커밋 SHA 7자리) |
| `k8s/**` | 없음 | Argo CD가 동기화 · 배포 |

### 접속 확인

```bash
$ aws eks update-kubeconfig --region ap-northeast-2 --name tf-core-gallery-eks-dev-eks-main
$ kubectl -n argocd get applications
$ kubectl -n gallery get gateway app -o jsonpath='{.status.addresses[0].value}'
```

출력된 주소에 브라우저로 접속해 이미지를 업로드해 확인한다. ALB가 준비되기까지 몇 분이 소요된다.

### 정리

워크플로에는 삭제 작업이 없으므로 로컬에서 실행한다. bootstrap-argocd를 먼저 삭제하고 core를 삭제한다.

```bash
# 1. bootstrap-argocd: root → gallery Application → Gallery 리소스(ALB · EBS) → Argo CD 순서로 정리된다
$ cd infra/bootstrap-argocd
$ terraform init -reconfigure -backend-config=env.dev.backend.hcl
$ terraform destroy -var-file=env.dev.tfvars

# 2. core
$ cd ../core
$ terraform init -reconfigure -backend-config=env.dev.backend.hcl
$ terraform destroy -var-file=env.dev.tfvars
```

core를 먼저 삭제하지 않는다. 클러스터가 삭제되면 bootstrap-argocd의 provider가 접속할 곳이 없어 bootstrap-argocd를 삭제할 수 없고, Argo CD가 생성한 ALB · EBS가 VPC 삭제를 차단한다.

ECR(shared)은 다음 실습에서 계속 사용하므로 유지한다. 모두 정리할 때는 마지막에 `infra/shared` 를 destroy한다.
