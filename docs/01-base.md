# 01. 출발점: 인프라와 Gallery 첫 배포

이 단계는 이후 모든 실습의 출발점이다. Terraform으로 VPC와 EKS Auto Mode 클러스터를 생성하고, Kubernetes Core에서 완성한 Gallery 매니페스트를 그대로 배포해 동작을 확인한다. 새로 작성하는 코드는 없다. 저장소에 이미 있는 코드를 읽고 실행한다.

| 항목 | 내용 |
|------|------|
| 생성하는 리소스 | VPC · 서브넷 4 · NAT 게이트웨이, EKS 클러스터 · IAM 역할 2, (배포 후) Auto Mode 노드 · ALB · EBS 볼륨 2 |
| 소요 시간 | 인프라 생성 약 12분, Gallery 배포 · ALB 준비 약 5분, 삭제 약 4분 |
| Cloud Native 참고 | 관리형 플랫폼의 책임 경계 · 실습 클러스터의 생성과 정리 · 외부 노출 · [실습] Gallery: EKS 첫 배포 |

## 목표

- 저장소 구성(`app/` · `k8s/` · `infra/` · `.github/`)과 Terraform 계층(network → platform)을 읽는다
- EKS Auto Mode 클러스터를 코드로 생성하고 kubectl로 접속한다
- Kubernetes Core 최종 Gallery를 EKS에 배포하고, ALB 주소로 업로드까지 확인한다
- 배포한 리소스를 순서대로 삭제한다

---

## 1. 저장소 구성

```text
gallery-eks/
├── .github/workflows/
│   ├── infra.core.review.yml PR: 코드 검사 + dev · prod plan  (gallery-ec2와 같음)
│   └── infra.core.deploy.yml 병합: dev apply → 승인 → prod apply
├── app/                      Gallery 소스(Spring Boot) + Dockerfile
├── k8s/                      Gallery 매니페스트
├── infra/
│   ├── bootstrap/            ① state 버킷          (gallery-ec2와 공용)
│   ├── global/               ② GitHub Actions 역할 (gallery-ec2와 공용)
│   └── core/                 ③ 서비스 인프라
│       └── modules/
│           ├── network/      VPC · 서브넷 · NAT 게이트웨이
│           └── platform/     EKS 클러스터 · IAM 역할 · 클러스터 관리자
└── docs/                     이 문서
```

`infra/` 의 구성 방식은 gallery-ec2와 같다. bootstrap · global은 두 저장소가 공용으로 사용하므로, gallery-ec2에서 이미 생성했으면 다시 실행하지 않는다. core만 저장소마다 state 위치가 다르다(`eks/core/{환경}/terraform.tfstate`).

gallery-ec2와 비교하면 core의 계층 구성이 다음과 같이 다르다.

| 계층 | gallery-ec2 | gallery-eks |
|------|------|------|
| network | VPC, 공용 2 · 사설 4(앱 2 · DB 2), NAT 1 | VPC, 공용 2 · 사설 2, NAT 1, 로드밸런서용 서브넷 태그 |
| platform | ALB · RDS · S3 | EKS 클러스터(Auto Mode) |
| workload | Launch Template · Auto Scaling Group | 없음. 워크로드는 `k8s/` 매니페스트가 담당한다 |

`.github/workflows/` 의 인프라 워크플로 두 개도 gallery-ec2와 같다(동시 실행 그룹 이름만 `gallery-eks-*`). `infra/core/**` 가 변경되는 PR에서 plan을 게시하고, 병합되면 배포한다. 이 단계에서는 인프라 코드를 변경하지 않으므로 워크플로가 실행되지 않는다. 인프라 구성을 직접 확인하기 위해 로컬에서 apply하고, 실습이 끝나면 삭제한다. 워크플로로 인프라를 배포하는 것은 02-ci부터다.

> ⚠️ **워크플로가 의도하지 않게 실행되는 경우:** deploy 워크플로는 `infra/core/**` 가 포함된 커밋이 main에 push되면 실행된다. 본인 저장소를 새로 생성하고 main을 처음 push하면 `infra/core/**` 전체가 새로 추가되는 것이므로 deploy가 실행될 수 있다. 이때 저장소 Secret `AWS_IAMROLE_ARN` 이 아직 없으면 OIDC 인증 단계에서 실패하고 리소스는 생성되지 않는다. Secret이 이미 등록되어 있으면 dev 인프라가 배포되고, prod 승인자가 지정되지 않았다면 prod까지 배포된다.
>
> 그래서 01-base에서는 다음을 지킨다.
>
> - **Secret은 02-ci에서 등록한다.** 01-base는 로컬 apply로만 진행한다.
> - **main에 `infra/core/**` 변경을 직접 push하지 않는다.** 인프라 변경은 02-ci부터 작업 브랜치 → PR → 병합으로만 반영한다.
> - **로컬 apply와 워크플로를 동시에 실행하지 않는다.** 두 실행이 같은 state(`eks/core/dev`)를 사용한다. state 잠금(`use_lockfile`)이 동시 변경을 차단하지만, 한쪽이 대기하거나 실패한다.
>
> 이미 Secret을 등록한 저장소라면 Actions 탭에서 `infra/core deploy` 워크플로를 **Disable workflow** 로 비활성화한 뒤 push하고, 02-ci에서 다시 활성화한다.

## 2. 인프라 코드 읽기

### 루트: 계층 연결

`infra/core/main.tf` 는 network의 출력(사설 서브넷 ID)을 platform의 입력으로 전달한다.

```hcl
module "platform" {
  source    = "./modules/platform"
  namespace = local.namespace

  eks_version                 = local.infra.eks.version
  eks_subnet_ids              = [module.network.subnet["private-a"].id, module.network.subnet["private-b"].id]
  eks_access_admin_principals = local.infra.eks.access_admin_principals
}

module "network" {
  source    = "./modules/network"
  namespace = local.namespace
}
```

클러스터에는 사설 서브넷만 지정한다. Auto Mode는 클러스터 서브넷에 노드를 배치하므로, 노드는 공인 IP 없이 사설 서브넷에서 실행되고 NAT 게이트웨이를 경유해 이미지를 pull한다.

### network: 로드밸런서용 서브넷 태그

`modules/network/locals.tf` 의 서브넷 정의에 태그가 추가되어 있다.

```hcl
  public_subnet = [{
    name = "public-a"

    cidr_block              = "10.0.1.0/24"
    availability_zone       = "ap-northeast-2a"
    map_public_ip_on_launch = true

    tags = {
      "kubernetes.io/role/elb" = "1"
    }
    }, {
```

| 서브넷 | 태그 | 용도 |
|------|------|------|
| 공용 `public-a` · `public-b` | `kubernetes.io/role/elb = 1` | 인터넷용 로드밸런서 |
| 사설 `private-a` · `private-b` | `kubernetes.io/role/internal-elb = 1` | 내부용 로드밸런서 |

Kubernetes에서 Gateway나 `LoadBalancer` 타입 Service를 생성하면 Auto Mode가 이 태그로 서브넷을 찾아 로드밸런서를 배치한다. 태그가 없으면 로드밸런서가 생성되지 않는다.

### platform: EKS Auto Mode 클러스터

`modules/platform/main-eks.tf` 의 핵심 설정이다.

```hcl
resource "aws_eks_cluster" "this" {
  name = "${local.namespace}-eks-${local.eks.name}"

  version  = local.eks.version
  role_arn = aws_iam_role.eks_cluster.arn

  # Auto Mode는 VPC CNI · kube-proxy · CoreDNS를 노드에 내장하므로 기본 애드온을 설치하지 않는다
  bootstrap_self_managed_addons = false

  ...

  compute_config {
    enabled       = true
    node_pools    = local.eks.compute_config.node_pools
    node_role_arn = aws_iam_role.eks_node.arn
  }

  kubernetes_network_config {
    elastic_load_balancing {
      enabled = true
    }
  }

  storage_config {
    block_storage {
      enabled = true
    }
  }
```

| 설정 | 의미 |
|------|------|
| `compute_config` | 노드 그룹 없이 Pod 요청에 맞춰 노드를 생성 · 정리한다. 노드 풀 `general-purpose` · `system` |
| `elastic_load_balancing` | Gateway · Service에 맞춰 ALB · NLB를 생성한다. AWS Load Balancer Controller를 설치하지 않는다 |
| `block_storage` | PVC에 맞춰 EBS 볼륨을 생성한다. EBS CSI 드라이버를 설치하지 않는다 |

세 기능은 함께 활성화해야 한다. 클러스터 역할에는 이 기능들이 사용하는 AWS 관리형 정책 5개가, 노드 역할에는 노드 실행과 ECR 이미지 pull에 필요한 정책 2개가 연결된다(`main-iam.tf`).

### platform: 클러스터 관리자

```hcl
  access_config {
    authentication_mode                         = local.eks.access_config.authentication_mode
    bootstrap_cluster_creator_admin_permissions = local.eks.access_config.bootstrap_cluster_creator_admin_permissions
  }
```

EKS에는 권한이 두 종류 있다. 클러스터를 생성 · 변경하는 **AWS API 권한**은 apply를 실행하는 주체의 IAM 정책이 결정하고, kubectl로 클러스터 안을 조작하는 **Kubernetes API 권한**은 클러스터의 access entry가 결정한다.

`bootstrap_cluster_creator_admin_permissions = false` 이므로 클러스터를 생성한 주체가 자동으로 access entry에 등록되지 않는다. 관리자는 `terraform.tfvars` 의 목록으로 지정하고, Terraform이 access entry와 `AmazonEKSClusterAdminPolicy` 연결을 생성한다.

```hcl
infra_eks_access_admin_principals = ["user/tf-core"]
```

목록에는 계정 ID를 뺀 주체 경로만 적는다. platform 모듈이 `data.aws_caller_identity` 의 계정 ID로 전체 ARN(`arn:aws:iam::{account-id}:user/tf-core`)을 완성한다. 실행 계정에서 가져오는 값은 계정 ID뿐이므로, 로컬에서 apply하든 GitHub Actions가 apply하든 관리자는 이 목록으로 고정된다.

| apply 실행 | AWS API 호출 주체 | kubectl 사용 |
|------|------|------|
| 로컬(액세스 키 · `aws login`) | `user/tf-core` | 가능. 목록에 있다 |
| GitHub Actions(OIDC) | 역할 세션 `assumed-role/tf-core-gallery-iamrole-github-actions/GitHubActions` | 불가능. 목록에 없다 |

Terraform의 EKS 작업은 모두 AWS API이므로 CI에 Kubernetes API 권한은 필요하지 않다. CI가 kubectl · Helm으로 클러스터 안을 조작해야 할 때 `"role/tf-core-gallery-iamrole-github-actions"` 를 목록에 추가한다.

> 💡 **회사 계정이라면:** 특정 개인의 IAM 사용자 대신 역할을 목록에 고정한다. 사람은 운영자 역할(예: `role/eks-admin`, IAM Identity Center 권한 세트 역할)을 assume하고, CI는 OIDC 역할을 사용한다. 담당자가 변경되어도 access entry와 코드는 그대로이고, 장기 액세스 키도 필요하지 않다. Identity Center 권한 세트 역할은 ARN에 경로(`aws-reserved/sso.amazonaws.com/…`)가 포함되므로 등록 형식을 확인한 뒤 사용한다.

### platform: Gateway API CRD 관리

Gallery는 Gateway API로 ALB를 생성한다. Auto Mode에서 Gateway API를 사용하려면 클러스터의 **Gateway API CRD 관리**를 Managed로 설정해야 하고, 그러면 EKS가 CRD를 설치 · 관리한다. AWS provider(6.x)의 `aws_eks_cluster` 에는 아직 이 설정 항목이 없으므로, `terraform_data` 가 클러스터 생성 직후 AWS CLI로 한 번 설정한다.

```hcl
resource "terraform_data" "eks_gateway_api" {
  triggers_replace = [aws_eks_cluster.this.id]

  provisioner "local-exec" {
    command = <<-EOT
      set -e
      update_id=$(aws eks update-cluster-config \
        --region ${local.region} \
        --name ${aws_eks_cluster.this.name} \
        --kubernetes-network-config '{"elasticLoadBalancing":{"enabled":true,"gatewayApi":{"crds":{"managed":${local.eks.kubernetes_network_config.elastic_load_balancing.gateway_api_crds_managed}}}}}' \
        --query update.id --output text)
      ...
```

설정 요청 뒤에는 update 상태가 `Successful` 이 될 때까지 대기한다. apply를 실행하는 환경에 AWS CLI가 있어야 한다.

## 3. 인프라 생성

### 준비

| 항목 | 확인 |
|------|------|
| ① bootstrap · ② global | gallery-ec2에서 생성되어 있다. 없으면 gallery-ec2 README의 배포 순서대로 먼저 생성한다 |
| `infra/core/providers.tf` | `backend "s3"` 의 `bucket` 이 state 버킷 이름과 같다 |
| `infra/core/terraform.tfvars` | `infra_eks_access_admin_principals` 에 kubectl을 사용할 IAM 주체가 있다 |
| 로컬 도구 | Terraform 1.17 이상, AWS CLI v2, kubectl 1.36 |

### init · plan · apply

```bash
$ cd infra/core
$ terraform init -backend-config=env.dev.backend.hcl
$ terraform plan -var-file=env.dev.tfvars -out=dev.tfplan
$ terraform apply dev.tfplan
```

plan의 마지막 줄에서 생성할 리소스 수를 확인한다.

```text
Plan: 29 to add, 0 to change, 0 to destroy.
```

apply 후반에 Gateway API CRD 설정 단계가 실행된다. 클러스터 생성 이후 약 2분 30초가 추가로 소요된다.

```text
module.platform.terraform_data.eks_gateway_api (local-exec): gateway api crds: InProgress
module.platform.terraform_data.eks_gateway_api (local-exec): gateway api crds: InProgress
...
module.platform.terraform_data.eks_gateway_api (local-exec): gateway api crds: Successful
module.platform.terraform_data.eks_gateway_api: Creation complete after 2m23s [id=7f2f8710-ee9b-09dc-d4ef-91fca519384f]
Apply complete! Resources: 29 added, 0 changed, 0 destroyed.
```

출력의 `platform_eks` 에서 클러스터 이름과 버전을 확인한다.

```text
platform_eks = {
  "arn" = "arn:aws:eks:ap-northeast-2:{account-id}:cluster/tf-core-gallery-eks-dev-eks-main"
  "cluster_security_group_id" = "sg-02f105213ad56b30e"
  "endpoint" = "https://714F4AD71F5C95C914295F37D881A805.gr7.ap-northeast-2.eks.amazonaws.com"
  "name" = "tf-core-gallery-eks-dev-eks-main"
  "node_role_arn" = "arn:aws:iam::{account-id}:role/tf-core-gallery-eks-dev-iamrole-eks-node"
  "version" = "1.36"
}
```

## 4. 클러스터 접속

kubeconfig에 클러스터를 추가하고 노드를 조회한다.

```bash
$ aws eks update-kubeconfig --region ap-northeast-2 --name tf-core-gallery-eks-dev-eks-main
$ kubectl get nodes
No resources found
```

노드가 없는 것이 정상이다. Auto Mode는 실행할 Pod가 생긴 뒤에 노드를 생성한다. 노드 풀과 노드 클래스는 준비되어 있다.

```bash
$ kubectl get nodepools,nodeclasses
NAME                                    NODECLASS   NODES   READY   AGE
nodepool.karpenter.sh/general-purpose   default     0       True    84s
nodepool.karpenter.sh/system            default     0       True    84s

NAME                                  ROLE                                       READY   AGE
nodeclass.eks.amazonaws.com/default   tf-core-gallery-eks-dev-iamrole-eks-node   True    84s
```

Gateway API CRD가 설치되어 있는지 확인한다. Gateway API 표준 리소스 9개와 AWS 확장 리소스 3개(`gateway.k8s.aws`)가 조회된다.

```bash
$ kubectl get crd -o name | grep gateway
customresourcedefinition.apiextensions.k8s.io/gatewayclasses.gateway.networking.k8s.io
customresourcedefinition.apiextensions.k8s.io/gateways.gateway.networking.k8s.io
customresourcedefinition.apiextensions.k8s.io/grpcroutes.gateway.networking.k8s.io
customresourcedefinition.apiextensions.k8s.io/httproutes.gateway.networking.k8s.io
customresourcedefinition.apiextensions.k8s.io/listenerruleconfigurations.gateway.k8s.aws
customresourcedefinition.apiextensions.k8s.io/listenersets.gateway.networking.k8s.io
customresourcedefinition.apiextensions.k8s.io/loadbalancerconfigurations.gateway.k8s.aws
customresourcedefinition.apiextensions.k8s.io/referencegrants.gateway.networking.k8s.io
customresourcedefinition.apiextensions.k8s.io/targetgroupconfigurations.gateway.k8s.aws
customresourcedefinition.apiextensions.k8s.io/tcproutes.gateway.networking.k8s.io
customresourcedefinition.apiextensions.k8s.io/tlsroutes.gateway.networking.k8s.io
customresourcedefinition.apiextensions.k8s.io/udproutes.gateway.networking.k8s.io
```

## 5. Gallery 매니페스트

`k8s/` 는 Kubernetes Core 최종 Gallery(`10/05/gallery`)에서 EKS 변형을 선택한 것이다. 각 파일의 내용은 Kubernetes Core와 같다.

| 파일 | 내용 | Kubernetes Core와의 관계 |
|------|------|------|
| `namespace.yaml` | Namespace `gallery` | 같다 |
| `storageclass.yaml` | StorageClass `ebs`(기본, gp3, 암호화) | `app-pvc/ebs.yaml` · `db-pvc/ebs.yaml` 에 중복된 StorageClass를 한 파일로 분리 |
| `db-secret.yaml` · `db-pvc.yaml` · `db-deploy.yaml` · `db-service.yaml` | MariaDB | `db-pvc/ebs.yaml` 의 PVC 부분 |
| `app-cm.yaml` · `app-pvc.yaml` · `app-deploy.yaml` · `app-service.yaml` · `app-pdb.yaml` | Gallery 앱(`dkrcore/gallery:2.0`, replicas 2) | `app-pvc/ebs.yaml` 의 PVC 부분 |
| `app-gateway.yaml` · `httproute.yaml` | GatewayClass `alb` · LoadBalancerConfiguration(internet-facing) · Gateway · HTTPRoute | `app-gateway/alb.yaml` |

StorageClass를 분리한 이유는 이후 Argo CD가 디렉터리 전체를 한 번에 적용하기 때문이다. 같은 리소스가 두 파일에 정의되어 있으면 어느 파일이 기준인지 모호해진다.

이 단계의 Gallery에는 다음 두 가지 한계가 있다. 상태를 클러스터 밖으로 이전하는 단계(04-stateless)에서 해결한다.

- **업로드 볼륨:** `app-uploads` 는 EBS(`ReadWriteOnce`)라서 한 노드에만 연결된다. app Pod 2개가 같은 노드에 배치될 때만 볼륨을 함께 사용할 수 있다. 롤링 업데이트나 노드 교체로 Pod가 다른 노드에 배치되면 볼륨을 연결하지 못한다.
- **DB 비밀번호:** `db-secret.yaml` 의 비밀번호는 실습용 값이 평문으로 기록되어 있다. 실제 서비스에서는 Git에 Secret을 두지 않는다.

## 6. Gallery 배포

Namespace를 먼저 생성한다. 디렉터리를 한 번에 적용하면 파일 이름 순서로 처리되어, Namespace보다 먼저 처리되는 리소스가 실패할 수 있다.

```bash
$ kubectl apply -f k8s/namespace.yaml
namespace/gallery created

$ kubectl apply -f k8s/
configmap/app created
deployment.apps/app created
gatewayclass.gateway.networking.k8s.io/alb created
loadbalancerconfiguration.gateway.k8s.aws/lb-configuration created
gateway.gateway.networking.k8s.io/app created
poddisruptionbudget.policy/app created
persistentvolumeclaim/app-uploads created
service/app created
deployment.apps/db created
persistentvolumeclaim/db-data created
secret/db created
service/db created
httproute.gateway.networking.k8s.io/route created
namespace/gallery unchanged
storageclass.storage.k8s.io/ebs created
```

db와 app의 롤아웃 완료를 확인한다. app은 initContainer(`wait-db`)가 DB 포트 응답을 확인한 뒤 시작한다.

```bash
$ kubectl -n gallery rollout status deploy/db --timeout=400s
Waiting for deployment "db" rollout to finish: 0 of 1 updated replicas are available...
deployment "db" successfully rolled out

$ kubectl -n gallery rollout status deploy/app --timeout=400s
Waiting for deployment "app" rollout to finish: 0 of 2 updated replicas are available...
Waiting for deployment "app" rollout to finish: 1 of 2 updated replicas are available...
deployment "app" successfully rolled out
```

Pod가 생성되자 Auto Mode가 노드 1개를 생성했다. Pod 3개가 같은 노드의 사설 서브넷 IP(`10.0.101.x`)로 실행되고, PVC 2개는 EBS 볼륨에 바인딩되었다.

```bash
$ kubectl get nodes
NAME                  STATUS   ROLES    AGE   VERSION
i-01fc3ede2b5850a22   Ready    <none>   60s   v1.36.5-eks-577a51e

$ kubectl -n gallery get pods,pvc -o wide
NAME                       READY   STATUS    RESTARTS   AGE   IP            NODE                  NOMINATED NODE   READINESS GATES
pod/app-6bb8bb5bcb-ggvks   1/1     Running   0          80s   10.0.101.50   i-01fc3ede2b5850a22   <none>           <none>
pod/app-6bb8bb5bcb-xzbg4   1/1     Running   0          80s   10.0.101.48   i-01fc3ede2b5850a22   <none>           <none>
pod/db-669d666df6-9sxsm    1/1     Running   0          80s   10.0.101.49   i-01fc3ede2b5850a22   <none>           <none>

NAME                                STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS   VOLUMEATTRIBUTESCLASS   AGE   VOLUMEMODE
persistentvolumeclaim/app-uploads   Bound    pvc-7ed3390c-658b-40c2-b4cb-01a1b81fad24   1Gi        RWO            ebs            <unset>                 80s   Filesystem
persistentvolumeclaim/db-data       Bound    pvc-f2d04c8b-ea71-4bff-958d-16f134103541   1Gi        RWO            ebs            <unset>                 80s   Filesystem
```

## 7. 동작 확인

### ALB 준비

Gateway가 `Programmed` 상태가 되면 ALB가 준비된 것이다. 생성에 몇 분이 소요된다.

```bash
$ kubectl -n gallery wait --for=condition=Programmed gateway/app --timeout=600s
gateway.gateway.networking.k8s.io/app condition met

$ kubectl get gatewayclass
NAME   CONTROLLER                      ACCEPTED   AGE
alb    eks.amazonaws.com/gateway-alb   True       2m8s

$ kubectl -n gallery get gateway,httproute
NAME                                    CLASS   ADDRESS                                                                 PROGRAMMED   AGE
gateway.gateway.networking.k8s.io/app   alb     k8s-gallery-app-{hash}-{id}.ap-northeast-2.elb.amazonaws.com   True         2m7s

NAME                                        HOSTNAMES   AGE
httproute.gateway.networking.k8s.io/route               2m7s
```

`ADDRESS` 가 ALB의 DNS 이름이다. DNS 전파 전에는 접속이 실패할 수 있으므로, 응답이 없으면 잠시 뒤 다시 시도한다.

### 화면 · 업로드

브라우저로 ALB 주소에 접속해 이미지를 업로드한다. 업로드한 이미지가 목록에 표시되면 성공이다. 이미지 파일은 app Pod의 `/gallery/uploads`(EBS 볼륨)에 저장된다.

```bash
$ kubectl -n gallery exec deploy/app -c gallery -- ls -la /gallery/uploads
total 24
drwxrwsr-x. 3 root    gallery  4096 Dec  7 12:09 .
drwxr-xr-x. 1 root    root       21 Oct 28 00:33 ..
-rw-r--r--. 1 gallery gallery    70 Dec  7 12:09 1000b1b345044f65817ec1a74954f29d.png
drwxrws---. 2 root    gallery 16384 Dec  7 12:08 lost+found
```

`lost+found` 는 EBS 볼륨의 파일 시스템이 생성한 디렉터리다. 디렉터리 그룹이 `gallery` 인 것은 Deployment의 `fsGroup: 10001` 이 볼륨에 적용되었기 때문이다.

## 8. 정리

Kubernetes 리소스를 먼저 삭제한다. Gateway · PVC가 잔존하면 Auto Mode가 생성한 ALB · EBS 볼륨도 Terraform 관리 밖에 잔존해, VPC 삭제가 실패하거나 요금이 계속 부과된다.

```bash
$ kubectl delete -f k8s/
...
httproute.gateway.networking.k8s.io "route" deleted from gallery namespace
namespace "gallery" deleted
storageclass.storage.k8s.io "ebs" deleted
```

잔존하는 노출 리소스와 볼륨이 없는지 확인한다. 클러스터 기본 Service 2개(ClusterIP)만 조회되면 된다.

```bash
$ kubectl get svc,ingress,gateway,pvc -A
NAMESPACE     NAME                                TYPE        CLUSTER-IP     EXTERNAL-IP   PORT(S)   AGE
default       service/kubernetes                  ClusterIP   172.20.0.1     <none>        443/TCP   10m
kube-system   service/eks-extension-metrics-api   ClusterIP   172.20.28.63   <none>        443/TCP   10m
```

Kubernetes 리소스를 삭제하면 Auto Mode가 ALB와 EBS 볼륨을 이어서 삭제한다. 콘솔의 EC2 > Load Balancers · Volumes에서 `k8s-gallery-` 로 시작하는 로드밸런서와 `gallery` Namespace의 볼륨이 없는지 확인한 뒤 인프라를 삭제한다.

```bash
$ cd infra/core
$ terraform destroy -var-file=env.dev.tfvars
...
Destroy complete! Resources: 29 destroyed.
```

실행 중이던 Auto Mode 노드는 클러스터를 삭제할 때 함께 정리된다. bootstrap · global은 다음 단계에서 계속 사용하므로 삭제하지 않는다.

## 다음 단계

[02-ci](02-ci.md): ECR 저장소를 Terraform으로 추가하고, `app/` 이 변경되면 GitHub Actions가 이미지를 빌드해 ECR에 push한다.
