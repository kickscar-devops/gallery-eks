# gallery-eks

Gallery 서비스를 EKS에 배포하는 저장소다. 인프라는 Terraform으로 생성하고, 애플리케이션은 ECR 이미지와 Argo CD로 배포한다. 같은 서비스를 EC2 Auto Scaling Group으로 배포하는 구성은 `gallery-ec2` 저장소다.

> 단계적으로 구성 중이다. 아래 **진행 상황**에 표시된 부분까지 동작한다.

> 단계별 실습 절차는 `docs/` 의 단계 문서(`01-base.md` …)를 참고한다.

---

## 진행 상황

| 단계 | 내용 | 상태 |
|------|------|------|
| 1 | `infra/core`: network(VPC) + platform(EKS Auto Mode) | 완료 |
| 2 | `infra/bootstrap` · `infra/global`: state 버킷, CI 역할 (gallery-ec2와 공용) | 완료 |
| 3 | `app/` · `k8s/`: 애플리케이션 소스(gallery-ec2와 같음)와 매니페스트(Kubernetes Core 최종 Gallery, EKS용) | 완료 |
| 3+ | `.github/workflows/infra.core.*`: 인프라 review · deploy 워크플로(gallery-ec2와 같음) | 완료 |
| 4 | ECR + 이미지 빌드 CI | 예정 |
| 5 | Argo CD 배포 | 예정 |

---

## 1. 프로젝트 구조

```text
gallery-eks/
├── .github/workflows/                 인프라 review · deploy 워크플로 (gallery-ec2와 같음)
├── app/                               Gallery 애플리케이션 소스(Spring Boot) + Dockerfile
├── k8s/                               Gallery 매니페스트 (Kubernetes Core 최종본의 EKS 변형)
├── docs/                              단계별 핸즈온 문서
├── infra/                             Terraform 코드
│   ├── bootstrap/                     ① state 버킷 (gallery-ec2와 공용)
│   ├── global/                        ② GitHub Actions용 AWS 권한 (gallery-ec2와 공용)
│   └── core/                          ③ Gallery 서비스 인프라
│       ├── modules/
│       │   ├── network/               VPC · 서브넷 · NAT 게이트웨이
│       │   └── platform/              EKS 클러스터 · IAM 역할 · 클러스터 관리자
│       ├── env.{dev,prod}.backend.hcl 환경별 state 위치
│       └── env.{dev,prod}.tfvars      환경별 값
└── tools/
    └── fmt.sh                         infra 전체 코드 정렬(terraform fmt)
```

`bootstrap` · `global` 은 `gallery-ec2` 와 같은 코드이고, 두 저장소가 같은 state 버킷 `tf-core-gallery-tfstate-*` 와 CI 역할 `tf-core-gallery-iamrole-github-actions` 를 사용한다. 한 번만 생성하고, 어느 한쪽 저장소에서 관리한다. `core` 는 저장소마다 state 위치를 나눈다.

| 루트 | state 위치 |
|------|------|
| `bootstrap` | 로컬 파일 `infra/bootstrap/terraform.tfstate` |
| `global` | 버킷의 `global/terraform.tfstate` |
| `core` (gallery-ec2) | 버킷의 `ec2/core/dev/…` · `ec2/core/prod/…` |
| `core` (gallery-eks) | 버킷의 `eks/core/dev/…` · `eks/core/prod/…` |

`infra/core` 의 구성 방식(루트 · 모듈 · 파일 이름 · 변수 전달)은 `gallery-ec2` 와 같다. 모듈은 계층(layer)으로 나뉘고, 앞 계층의 출력을 뒤 계층이 받는다.

```text
network ──(VPC · 서브넷)──▶ platform
```

| 모듈 | 생성하는 리소스 | gallery-ec2와 다른 점 |
|------|------|------|
| `network` | VPC, 공용 서브넷 2 · 사설 서브넷 2, 인터넷 게이트웨이, NAT 게이트웨이 1 | RDS용 사설 서브넷이 없다. 서브넷에 로드밸런서용 태그가 붙는다 |
| `platform` | EKS 클러스터(Auto Mode), 클러스터 역할, 노드 역할, 관리자 access entry | ALB · RDS · S3 대신 EKS가 들어간다 |

### 서브넷 태그

EKS Auto Mode는 Kubernetes에서 로드밸런서를 요청받으면 태그로 서브넷을 찾는다.

| 서브넷 | 태그 | 사용처 |
|------|------|------|
| 공용 `public-a` · `public-b` | `kubernetes.io/role/elb = 1` | 인터넷용 로드밸런서 |
| 사설 `private-a` · `private-b` | `kubernetes.io/role/internal-elb = 1` | 내부용 로드밸런서 |

노드는 클러스터에 지정한 사설 서브넷에서 실행되고, NAT 게이트웨이를 거쳐 이미지를 받는다.

### EKS Auto Mode

노드 그룹을 따로 만들지 않는다. Pod가 생성되면 Auto Mode가 노드를 생성하고, Pod가 없어지면 노드를 정리한다. 로드밸런서와 EBS 볼륨도 Auto Mode가 관리하므로 AWS Load Balancer Controller · EBS CSI 드라이버를 설치하지 않는다.

| 설정 | 값 | 이유 |
|------|------|------|
| `node_pools` | `general-purpose`, `system` | Auto Mode 기본 노드 풀 |
| `bootstrap_self_managed_addons` | `false` | VPC CNI · kube-proxy · CoreDNS가 Auto Mode 노드에 내장되어 있다 |
| `upgrade_policy.support_type` | `STANDARD` | 표준 지원이 끝난 버전에 연장 지원 요금이 부과되지 않는다 |
| `bootstrap_cluster_creator_admin_permissions` | `false` | 생성한 주체가 아니라 `infra_eks_access_admin_principals` 목록이 관리자가 된다 |
| Gateway API CRD 관리 | Managed | EKS가 Gateway API CRD를 설치 · 관리한다. `k8s/` 의 Gateway(ALB)에 필요하다 |

Gateway API CRD 관리는 AWS provider(6.x)의 `aws_eks_cluster` 에 아직 설정 항목이 없다. 그래서 `terraform_data.eks_gateway_api` 가 클러스터 생성 직후 AWS CLI(`aws eks update-cluster-config`)로 한 번 설정한다. apply를 실행하는 곳(로컬 · GitHub Actions)에 AWS CLI가 있어야 한다.

### 매니페스트 (`k8s/`)

Kubernetes Core 최종 Gallery(`10/05/gallery`)에서 EKS 변형만 골랐다. RDS · S3를 쓰지 않으므로 DB는 클러스터 안 MariaDB, 업로드 파일은 EBS 볼륨에 저장한다.

| 파일 | 내용 | Kubernetes Core에서 |
|------|------|------|
| `namespace.yaml` | Namespace `gallery` | 그대로 |
| `storageclass.yaml` | StorageClass `ebs` (기본, gp3, 암호화) | `app-pvc/ebs.yaml` · `db-pvc/ebs.yaml` 에 중복되어 있던 것을 분리 |
| `db-secret.yaml` · `db-pvc.yaml` · `db-deploy.yaml` · `db-service.yaml` | MariaDB | `db-pvc/ebs.yaml` 의 PVC 부분 |
| `app-cm.yaml` · `app-pvc.yaml` · `app-deploy.yaml` · `app-service.yaml` · `app-pdb.yaml` | Gallery 앱 | `app-pvc/ebs.yaml` 의 PVC 부분 |
| `app-gateway.yaml` · `httproute.yaml` | GatewayClass `alb` · LoadBalancerConfiguration(internet-facing) · Gateway · HTTPRoute | `app-gateway/alb.yaml` |

> ⚠️ `db-secret.yaml` 의 비밀번호는 실습용 값이다. 실제 서비스에서는 Git에 Secret을 두지 않는다.
>
> ⚠️ 업로드 볼륨(`app-uploads`)은 EBS(`ReadWriteOnce`)라서 한 노드에만 연결된다. app Pod 2개가 같은 노드에 있을 때만 함께 사용할 수 있고, 다른 노드에 배치되면 볼륨을 연결하지 못한다.

---

## 2. 배포

> **과금:** EKS 클러스터, NAT 게이트웨이, Auto Mode 노드(EC2)는 사용하는 동안 요금이 부과된다. 실습이 끝나면 삭제한다.

> ① bootstrap · ② global은 `gallery-ec2` 와 공용이다. 다른 저장소에서 이미 생성했으면 건너뛰고 ③ core부터 배포한다. 처음이면 `gallery-ec2` README의 배포 순서대로 bootstrap → global을 먼저 apply한다.

### 준비: 값 바꾸기

| 파일 | 항목 | 값 |
|------|------|------|
| `infra/core/providers.tf` | `backend "s3"` 의 `bucket` | state 버킷 이름(`tf-core-gallery-tfstate-{UNIQUE-S3BUCKET-PREFIX}`) |
| `infra/core/terraform.tfvars` | `infra_eks_access_admin_principals` | kubectl을 사용할 IAM 주체(예: `user/{IAM_USER_NAME}`). ARN의 계정 ID는 Terraform이 실행 계정으로 채운다 |

### 생성

```bash
$ cd infra/core
$ terraform init -backend-config=env.dev.backend.hcl
$ terraform plan -var-file=env.dev.tfvars
$ terraform apply -var-file=env.dev.tfvars
```

환경을 바꿀 때는 `init -reconfigure -backend-config=env.prod.backend.hcl` 로 state 위치를 먼저 바꾼다.

### 접속 확인

```bash
$ aws eks update-kubeconfig --region ap-northeast-2 --name tf-core-gallery-eks-dev-eks-main
$ kubectl get nodes
```

Pod가 없으면 노드도 없으므로 처음에는 `No resources found` 가 출력된다.

### Gallery 배포

Namespace를 먼저 생성한 뒤 디렉터리 전체를 적용한다.

```bash
$ kubectl apply -f k8s/namespace.yaml
$ kubectl apply -f k8s/
$ kubectl -n gallery rollout status deploy/app
$ kubectl -n gallery wait --for=condition=Programmed gateway/app --timeout=10m
$ kubectl -n gallery get gateway app -o jsonpath='{.status.addresses[0].value}'
```

ALB가 준비되기까지 몇 분 걸린다. 출력된 주소를 브라우저로 열고 이미지를 업로드해 확인한다.

### 삭제

Kubernetes로 생성한 로드밸런서 · 볼륨을 먼저 삭제한 뒤 destroy한다. Gateway · `LoadBalancer` 타입 Service · Ingress · PVC가 남아 있으면 Auto Mode가 생성한 로드밸런서 · ENI가 VPC 삭제를 막는다.

```bash
$ kubectl delete -f k8s/
$ kubectl get svc,ingress,gateway,pvc -A
$ terraform destroy -var-file=env.dev.tfvars
```

`default/kubernetes` · `kube-system/eks-extension-metrics-api` 는 클러스터 기본 Service(ClusterIP)이므로 남아 있어도 된다. 실행 중인 Auto Mode 노드는 클러스터를 삭제할 때 함께 정리된다.
