# AWS 실습 환경 · dev

서울 리전에서 두 Terraform 모듈의 수명을 분리한다. 같은 VPC에서 Jenkins
에이전트는 [EKS 프라이빗 API](https://docs.aws.amazon.com/eks/latest/userguide/cluster-endpoint.html)를 사용하고 외부 kubectl은 운영자 IPv4
한 개만 허용한다.

| 실행 주체                                                                     | 관리 대상                                                  | 상태 보관                                                                                                             |
|-------------------------------------------------------------------------------|------------------------------------------------------------|-----------------------------------------------------------------------------------------------------------------------|
| 로컬 `personal` · [bootstrap-module](../.terraform-config/bootstrap-module)   | VPC, 서브넷 2개, IAM, S3, Jenkins 컨트롤러 및 에이전트 2대 | 로컬 `terraform.tfstate`. 암호화 백업 필수                                                                            |
| Jenkins `infra` · [kubernetes-module](../.terraform-config/kubernetes-module) | EKS 1.36, ARM64 워커 1대, 애드온, 접근 권한, ECR           | [S3 상태와 잠금](https://developer.hashicorp.com/terraform/language/backend/s3) · `dev/kubernetes.tfstate`, `.tflock` |
| Jenkins `deploy` · [Jenkinsfile](../Jenkinsfile)                              | 앱 이미지, Deployment, Service                             | ECR 다이제스트와 EKS의 활성 슬롯                                                                                      |

## 1. 개인 계정 확인

`sandbox/deployment/kubernetes`에서 AWS CLI v2, Session Manager 플러그인, Terraform 1.10 이상 2
미만, [kubectl](https://docs.aws.amazon.com/eks/latest/userguide/install-kubectl.html) 1.36, OpenSSL을 준비한다.
기존 단일 모듈을 사용했다면 **이전 로컬 상태의 관리 리소스가 0개일 때만** 새로 시작한다. 남아 있다면 기존 코드와 상태를 백업하고 먼저 이전 환경을 정리하거나 상태를 이관한다.

`.terraform-config/bootstrap-module/terraform.tfvars`에 별도로 확인한 개인 계정 번호와 현재 공인 IP를
입력한다. [상태와 계획 파일](https://developer.hashicorp.com/terraform/language/state/sensitive-data), 변수, kubeconfig는 Git에 올리지
않는다.

```hcl
personal_account_id = "<개인 계정 12자리>"
operator_cidr       = "<공인 IPv4>/32"
```

새 Bash에서 시작한다. 이후 명령은 같은 세션에서
실행한다. [호출 계정](https://docs.aws.amazon.com/cli/latest/reference/sts/get-caller-identity.html)
과 [Terraform 허용 계정](../.terraform-config/bootstrap-module/main.tf)이 일치해야 한다.

```bash
bash --noprofile --norc
```

```bash
set -euo pipefail
umask 077
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_WEB_IDENTITY_TOKEN_FILE AWS_ROLE_ARN AWS_ENDPOINT_URL
export AWS_PROFILE=personal AWS_DEFAULT_PROFILE=personal AWS_REGION=ap-northeast-2 AWS_PAGER=""
tf=.terraform-config/bootstrap-module
lab=kubernetes-lab
ctx=personal-kubernetes-lab
expected=$(awk -F'"' '/^personal_account_id[[:space:]]*=/ {print $2}' "$tf/terraform.tfvars")
account=$(aws --profile personal sts get-caller-identity --query Account --output text)
[[ "$expected" =~ ^[0-9]{12}$ && "$account" == "$expected" ]] || exit 1
mkdir -p .aws/.local
export PATH="$PWD/.aws/.local/bin:$HOME/.local/bin:$PATH"
export KUBECONFIG="$PWD/.aws/.local/kubeconfig"
```

## 2. 최초 구축과 변경

`personal`의 IAM 사용자를 EKS 운영자로 등록한다. [계정 제한](../.terraform-config/bootstrap-module/main.tf)과 `/32`를 확인하고 실행한다. 공인 IP가 바뀌면
여기서 다시 적용한 뒤 Jenkins에서 `APPLY`를 실행한다.

```bash
terraform -chdir="$tf" init -lockfile=readonly
terraform -chdir="$tf" validate
terraform -chdir="$tf" plan -out=dev.tfplan
```

**비용 발생 시작** — 추가·교체 대상을 검토하고 실행한다. 컨트롤러와 infra는 각 `t4g.medium`, deploy는 `t4g.large`다. 세 인스턴스는 퍼블릭 서브넷에서 외부 패키지에 접근한다.
컨트롤러의 8080은 에이전트 보안 그룹에만 열고
운영자는 [SSM 터널](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-sessions-start.html)
을 쓴다.
AMI나 [초기화 코드](../.terraform-config/bootstrap-module/controller.tftpl) 변경으로 컨트롤러를 교체하면 루트 디스크의 Jenkins 설정과 이력이 사라지므로 먼저
백업한다.

```bash
terraform -chdir="$tf" apply dev.tfplan
```

[EC2 역할](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-roles-for-amazon-ec2.html)
별로 [권한](../.terraform-config/bootstrap-module/iam.tf)을 분리한다. 로컬 AWS 키를 Jenkins에 복사하지
않는다. [EKS 추가 보안 그룹](https://docs.aws.amazon.com/eks/latest/userguide/sec-group-reqs.html)은 에이전트에서 API로 향하는 TCP 443을
허용한다.
S3에 `dev/infra.tfvars.json`과 [에이전트 등록 키](../.terraform-config/bootstrap-module/agent.tftpl)를 별도 경로로 저장한다. 등록 키는 컨트롤러만 쓰고
각 에이전트가 자기 키만 읽는다. 버킷과 Jenkins 로그는 관리자만 열람한다.

## 3. Jenkins 접속과 첫 빌드

인스턴스가 SSM에 등록된 뒤 세션을 연다.

```bash
instance=$(terraform -chdir="$tf" output -raw jenkins_instance_id)
aws --profile personal ssm start-session --target "$instance"
```

EC2 세션에서 초기화를 확인한다. 최초 비밀번호는 설치 화면에만 입력하고 출력이나 스크린샷을 공유하지 않는다.

```bash
sudo cloud-init status --wait
sudo docker ps --filter name=jenkins
sudo docker exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword
exit
```

같은 셸에서 터널을 연다. 이후 셸 명령은 터널을 종료하거나 다른 터미널에서 1절을 다시 실행한 뒤 진행한다. `http://127.0.0.1:18082`로 접속해 관리자를
만들고 [Job 등록과 첫 빌드](../docs/07-jenkins-blue-green.md)를
마친다. 터널을 종료해도 EC2의 Jenkins는 계속 실행된다.

```bash
instance=$(terraform -chdir=.terraform-config/bootstrap-module output -raw jenkins_instance_id)
aws --profile personal --region ap-northeast-2 ssm start-session --target "$instance" \
  --document-name AWS-StartPortForwardingSession \
  --parameters '{"portNumber":["8080"],"localPortNumber":["18082"]}'
```

[두 Job](../docs/07-jenkins-blue-green.md)을 등록하고 `kubernetes-infra`에서 `PLAN` → `APPLY` 승인 → `kubernetes-deploy` 성공을 확인한다.
`infra`는 [EKS 접근 항목](https://docs.aws.amazon.com/eks/latest/userguide/access-entries.html)
과 [네임스페이스·RBAC·StorageClass](kube_config/bootstrap.yaml)를 준비한다.
`deploy` 역할의 `kubernetes-lab:delivery` 그룹은 `boot-helm`과 `boot-delivery`에서만 배포한다. Secret 권한은 Helm 이력용 `boot-helm`에만 부여한다.
워커는 `t4g.large` 1대이며 [Metrics Server](https://docs.aws.amazon.com/eks/latest/userguide/metrics-server.html)
와 [Pod Identity](https://docs.aws.amazon.com/eks/latest/userguide/add-ons-iam.html)를
사용하는 [EBS CSI](https://docs.aws.amazon.com/eks/latest/userguide/ebs-csi.html)가 설치된다.

```bash
aws --profile personal eks update-kubeconfig --name "$lab" --alias "$ctx" --kubeconfig "$KUBECONFIG"
kubectl --context "$ctx" get nodes
kubectl --context "$ctx" -n kube-system get pods
kubectl --context "$ctx" get svc -A --field-selector metadata.name=pod-api
```

## 4. 실습용 앱 배포

첫 빌드 성공 후 1절의 셸에서 실행한다. `source_ns`에 성공한 배포의 네임스페이스를 지정한다. 선택한 환경의 활성 슬롯에서 ECR 다이제스트를
읽어 [Kustomize](https://kubernetes.io/docs/tasks/manage-kubernetes-objects/kustomization/)에 전달한다. 이후 CI가 새 버전을 배포해도
`boot-lab`은 이 절을 다시 실행할 때까지 그대로 유지된다.

```bash
source_ns=boot-delivery  # KUSTOMIZE는 boot-delivery, HELM은 boot-helm
repo=$(terraform -chdir="$tf" output -raw repository_url)
slot=$(kubectl --context "$ctx" -n "$source_ns" get svc pod-api -o jsonpath='{.spec.selector.slot}')
[[ "$slot" == blue || "$slot" == green ]] || exit 1
image=$(kubectl --context "$ctx" -n "$source_ns" get deployment "pod-api-$slot" \
  -o jsonpath='{.spec.template.spec.containers[0].image}')
digest=${image##*@}
[[ "$image" == "$repo@$digest" && "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || exit 1
mkdir -p .aws/.local/release
cat > .aws/.local/release/kustomization.yaml <<EOF
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources: [../../kube_config/overlays/dev]
images:
  - name: kubernetes-lab
    newName: "$repo"
    digest: "$digest"
EOF
existing=$(kubectl --context "$ctx" -n boot-lab get secret "$lab-secret" --ignore-not-found -o name)
if [[ -z "$existing" ]]; then
  openssl rand -hex 24 | kubectl --context "$ctx" -n boot-lab \
    create secret generic "$lab-secret" --from-file=token=/dev/stdin
fi
kubectl --context "$ctx" apply -k .aws/.local/release
kubectl --context "$ctx" -n boot-lab rollout status "deployment/$lab" --timeout=5m
kubectl --context "$ctx" -n boot-lab get pods,pvc,hpa
```

[HTTP 요청](../http/pod.http)에서 `message`, `secretConfigured`와 두 상태 검사를 확인한다.

## 5. 이전 EKS 앱 배포 검증 기록

아래는 이전에 삭제한 실습 환경의 기록이다. 이번 EC2 Jenkins, Blue/Green, EBS 및 HPA 구성의 실행 결과는 포함하지 않는다.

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

## 6. 실습 종료

1. **실습 환경 삭제** — 보관할 데이터를 백업한다. `kubernetes-infra`에서 `DESTROY`로 직접 실행해 계획을 확인하고 승인한다. 세 실습 네임스페이스, PVC와 연결된 EBS, EKS와
   전용 ECR의 **모든 이미지**를 삭제한다. 실패하면 남은 PV와 EBS부터 확인한다. Jenkins와 VPC는 남으며 EC2 3대, 디스크, 공인 IPv4, S3 비용이 계속 발생한다.
2. **전체 종료** — Job을 비활성화하고 실행 중인 빌드가 없는지 확인한다. 1절 셸에서 아래 명령으로 Jenkins가 관리하는 상태가 비었는지 확인한다. EKS, ECR과 실습 EBS가 실제로 삭제됐는지도
   서울 리전 콘솔에서 대조한다.

```bash
bucket=$(terraform -chdir="$tf" output -raw state_bucket)
aws --profile personal s3 cp "s3://$bucket/dev/kubernetes.tfstate" - |
  jq -e '[.resources[] | select(.mode == "managed") | .instances[]] | length == 0'
terraform -chdir="$tf" plan -destroy -out=destroy.tfplan
```

상태 확인에 실패하면 중단한다. 최초 구축만 하고 EKS를 만든 적이 없다면 상태 파일이 없을 수 있다.
삭제 계획을 검토하고 Jenkins 백업을 마친 뒤 [전용 버킷 비우기](https://docs.aws.amazon.com/AmazonS3/latest/userguide/empty-bucket.html)로 모든
버전과 삭제 마커를 제거한다.
`force_destroy=false`이므로 비어 있지 않으면 버킷은 삭제되지 않는다. **로컬 상태는 삭제가 끝날 때까지 보관한다.**

```bash
terraform -chdir="$tf" apply destroy.tfplan
terraform -chdir="$tf" state list
exit
```
