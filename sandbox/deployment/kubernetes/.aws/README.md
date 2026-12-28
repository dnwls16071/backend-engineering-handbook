# Kubernetes 실습 환경

| 환경                                                   | 배포 대상      | 설정                                                                  |
|--------------------------------------------------------|----------------|-----------------------------------------------------------------------|
| [local](kube_config/overlays/local/kustomization.yaml) | Docker Desktop | [로컬 실습](../README.md), `docker-desktop` 컨텍스트                  |
| [dev](kube_config/overlays/dev/kustomization.yaml)     | Amazon EKS     | [Terraform](eks_config/dev/main.tf), AWS 프로필 `personal`, 서울 리전 |

두 환경은 [공통 YAML](kube_config/base/kubernetes-lab.yaml)을 공유한다. [dev 패치](kube_config/overlays/dev/kustomization.yaml)는 PVC와
마운트, HPA, 부하 Job을 제외한다. 앱은 ClusterIP로만 노출한다.

## 1. 개인 계정 확인

`sandbox/deployment/kubernetes`에서 시작한다. 아래 명령은 같은 Bash 세션에서 실행한다. 기존 배포를 확인할 때는 1절에서 계정을 확인한 뒤 5절로 이동한다.

최초 구성 시 `.aws/eks_config/dev/terraform.tfvars`에 직접 확인한 개인 계정 번호와 운영자 공인 IP를 입력한다.
기존 [상태 파일](https://developer.hashicorp.com/terraform/language/state/sensitive-data)과 변수 파일은 그대로 둔다.

```hcl
personal_account_id = "<개인 계정 12자리>"
operator_cidr       = "<현재 공인 IPv4>/32"
```

[호출 계정](https://docs.aws.amazon.com/cli/latest/reference/sts/get-caller-identity.html)이 다르면 중단한다.
Terraform도 [allowed_account_ids](eks_config/dev/versions.tf)로 같은 계정만 허용한다.

```bash
bash --noprofile --norc
```

```bash
set -euo pipefail
umask 077
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_WEB_IDENTITY_TOKEN_FILE AWS_ROLE_ARN
export AWS_PROFILE=personal AWS_REGION=ap-northeast-2 AWS_PAGER=""
tf=.aws/eks_config/dev
lab=kubernetes-lab
expected=$(awk -F'"' '/^personal_account_id[[:space:]]*=/ {print $2}' "$tf/terraform.tfvars")
account=$(aws --profile personal --region "$AWS_REGION" sts get-caller-identity --query Account --output text)
[[ "$expected" =~ ^[0-9]{12}$ && "$account" == "$expected" ]] || exit 1
mkdir -p .aws/.local
export KUBECONFIG="$PWD/.aws/.local/kubeconfig"
ctx=personal-kubernetes-lab
client=.aws/.local/bin/kubectl
```

## 2. 인프라 구성

[구성](eks_config/dev/main.tf)은 EKS 1.36, ARM64 `t4g.medium` 한 대, 두 가용 영역의 퍼블릭 서브넷과 ECR을
만든다. [클러스터 API](https://docs.aws.amazon.com/eks/latest/userguide/cluster-endpoint.html)는 내부 접속을 허용하고 외부 접속은 운영자 IPv4
`/32`로 제한한다.

```bash
terraform -chdir="$tf" init
terraform -chdir="$tf" plan -out=lab.tfplan
```

계획을 확인하고 변경이 필요한 경우에만 적용한다.

```bash
terraform -chdir="$tf" apply lab.tfplan
```

## 3. ARM64 이미지 업로드

[개인 ECR](https://docs.aws.amazon.com/AmazonECR/latest/userguide/docker-push-ecr-image.html)에 새 태그로 업로드한다. 기존 이미지로 재배포할
때는 저장된 `.aws/.local/digest`를 확인하고 4절로 이동한다.

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 25)
./gradlew test bootJar
repo=$(terraform -chdir="$tf" output -raw repository_url)
[[ "$repo" == "$account.dkr.ecr.$AWS_REGION.amazonaws.com/$lab" ]]
tag="arm64-$(date -u +%Y%m%d%H%M%S)"
docker --context desktop-linux build --platform linux/arm64 -t "$repo:$tag" .
aws --profile personal --region "$AWS_REGION" ecr get-login-password |
  docker --context desktop-linux login --username AWS --password-stdin "${repo%%/*}"
docker --context desktop-linux push --platform linux/arm64 "$repo:$tag"
aws --profile personal --region "$AWS_REGION" ecr describe-images --repository-name "$lab" \
  --image-ids "imageTag=$tag" --query 'imageDetails[0].imageDigest' --output text > .aws/.local/digest
```

## 4. dev 배포

[호환되는 kubectl](https://docs.aws.amazon.com/eks/latest/userguide/install-kubectl.html)을 `.aws/.local/bin/kubectl`에
둔다. [별도 kubeconfig](https://docs.aws.amazon.com/cli/latest/reference/eks/update-kubeconfig.html)를
만들고 [Kustomize](https://kubernetes.io/docs/tasks/manage-kubernetes-objects/kustomization/)로 ECR 주소와 다이제스트를 주입한다. `dev`
오버레이만 직접 적용하면 로컬 이미지 이름이 남는다.

```bash
aws --profile personal --region "$AWS_REGION" eks update-kubeconfig --name "$lab" \
  --kubeconfig "$KUBECONFIG" --alias "$ctx" --user-alias "$ctx"
repo=$(terraform -chdir="$tf" output -raw repository_url)
[[ "$repo" == "$account.dkr.ecr.$AWS_REGION.amazonaws.com/$lab" ]]
digest=$(cat .aws/.local/digest)
[[ "$digest" =~ ^sha256:[a-f0-9]{64}$ ]]
mkdir -p .aws/.local/release
cat > .aws/.local/release/kustomization.yaml <<YAML
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - ../../kube_config/overlays/dev
images:
  - name: kubernetes-lab
    newName: $repo
    digest: $digest
YAML
ns=$("$client" --context "$ctx" get namespace boot-lab --ignore-not-found -o name)
if [[ -z "$ns" ]]; then "$client" --context "$ctx" create namespace boot-lab; fi
secret=$("$client" --context "$ctx" -n boot-lab get secret "$lab-secret" --ignore-not-found -o name)
if [[ -z "$secret" ]]; then
  openssl rand -hex 24 | "$client" --context "$ctx" -n boot-lab \
    create secret generic "$lab-secret" --from-file=token=/dev/stdin
fi
"$client" --context "$ctx" apply -k .aws/.local/release
"$client" --context "$ctx" -n boot-lab rollout status "deployment/$lab" --timeout=180s
```

## 5. Pod와 응답 검증

**dev · Amazon EKS** — 1절에서 개인 계정을 확인한 뒤 Pod의 `IMAGE`를 ECR 다이제스트와 대조한다. Docker
Desktop은 [local 접속 명령](../README.md#환경별-pod-요청)을 사용한다.

```bash
cat .aws/.local/digest
"$client" --context "$ctx" -n boot-lab get pods -l "app.kubernetes.io/name=$lab" \
  -o custom-columns='POD:.metadata.name,READY:.status.containerStatuses[0].ready,IMAGE:.status.containerStatuses[0].imageID'
```

[포트 포워딩](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_port-forward/)을 실행한
상태에서 [pod.http](../http/pod.http)의 `[dev]` 요청을 실행한다.

```sh
AWS_PROFILE=personal .aws/.local/bin/kubectl --kubeconfig .aws/.local/kubeconfig \
  --context personal-kubernetes-lab -n boot-lab port-forward svc/kubernetes-lab 18081:80
```

`name`이 조회한 Pod와 같은지, `message`가 `Hello from Amazon EKS`인지, 두 검사가 `UP`인지 확인한 뒤 Ctrl+C로 종료한다.

### dev 배포 검증 기록

2026-12-28 13:34 KST에 기록한 배포 결과를 같은 날 14:14 KST에 서울 리전의 개인 EKS에서 다시 확인했다. 최초 배포와 재검증 모두 `GET /pod`가 HTTP 200을 반환했고 두 상태
검사는 `UP`이었다.

| 재검증 항목                                                                                       | 관측 결과                                                                                                        |
|---------------------------------------------------------------------------------------------------|------------------------------------------------------------------------------------------------------------------|
| [EKS 클러스터](https://docs.aws.amazon.com/cli/latest/reference/eks/describe-cluster.html)와 노드 | Kubernetes 1.36, 클러스터와 노드 그룹 모두 `ACTIVE`. ARM64 `t4g.medium` 노드 1대가 `Ready`                       |
| [ECR 이미지](https://docs.aws.amazon.com/cli/latest/reference/ecr/describe-images.html)           | 최초 배포 기록의 다이제스트, ECR 조회값, 실행 중인 컨테이너의 `imageID` 다이제스트가 모두 일치                   |
| Deployment와 Pod                                                                                  | 복제본 1개 중 1개 가용. Pod는 `Running`, `Ready`, 재시작 0회                                                     |
| Service와 EndpointSlice                                                                           | `ClusterIP`의 80번 포트에 대응하는 준비된 엔드포인트 1개가 해당 Pod의 8080번 포트를 가리킴                       |
| `GET /pod`                                                                                        | HTTP 200. 응답의 `name`이 실행 중인 Pod와 일치. `message`는 `Hello from Amazon EKS`, `secretConfigured`는 `true` |
| `GET /actuator/health/liveness`                                                                   | HTTP 200 · `UP`                                                                                                  |
| `GET /actuator/health/readiness`                                                                  | HTTP 200 · `UP`                                                                                                  |

HTTP 요청은 위의 `kubectl port-forward`로 확인했다. 외부 공개 경로와 여러 Pod 간 부하 분산은 검증 범위에서 제외했다. PVC와 HPA 부하
실습은 [local 5단계](../docs/05-storage-and-scaling.md)에서 다룬다.

## 6. 실습 종료

Pod를 중지해도 [EKS 요금](https://aws.amazon.com/eks/pricing/)은 계속 발생한다. 인프라를 삭제할 때만 1절의 개인 계정 확인을 다시
거치고 [삭제 계획](https://developer.hashicorp.com/terraform/cli/commands/plan#planning-modes)을 검토한다.

```bash
terraform -chdir="$tf" plan -destroy -out=destroy.tfplan
aws --profile personal --region "$AWS_REGION" ecr list-images --repository-name "$lab"
```

개인 실습 리소스만 포함됐는지 확인한 후 실행한다. ECR 저장소는 비어 있어야 한다. 다른 이미지가 있으면 해당 이미지의 용도를 먼저 확인한다.

```bash
digest=$(cat .aws/.local/digest)
[[ "$digest" =~ ^sha256:[a-f0-9]{64}$ ]]
aws --profile personal --region "$AWS_REGION" ecr batch-delete-image \
  --repository-name "$lab" --image-ids "imageDigest=$digest"
terraform -chdir="$tf" apply destroy.tfplan
terraform -chdir="$tf" state list
```

AWS에서 클러스터, 노드, 볼륨, ECR, 전용 VPC가 제거됐는지 확인한다. `exit`로 실습용 Bash 세션을 종료한다.
