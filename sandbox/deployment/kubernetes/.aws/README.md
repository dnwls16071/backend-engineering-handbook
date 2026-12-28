# AWS 실습 환경 · dev

[Terraform](../.terraform-config/kubernetes-module)으로 서울 리전에 전용 VPC, EKS 1.36, ARM64 워커와 Jenkins용 EC2 각 1대(각각
`t4g.large`), ECR을 만든다.
두 인스턴스는 퍼블릭 서브넷에서 외부 패키지와 이미지에 접근한다. Jenkins는 인바운드 규칙
없이 [SSM](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-sessions-start.html)
으로 관리한다.
[EKS API](https://docs.aws.amazon.com/eks/latest/userguide/cluster-endpoint.html)는 VPC 내부에서 프라이빗 엔드포인트를 사용하고 외부 접근은 운영자
IPv4 한 개로 제한한다.

## 1. 개인 계정 확인

`sandbox/deployment/kubernetes`에서 AWS CLI v2, Session Manager 플러그인, Terraform 1.6 이상 2
미만, [kubectl](https://docs.aws.amazon.com/eks/latest/userguide/install-kubectl.html) 1.36, OpenSSL을 준비한다.
`.terraform-config/kubernetes-module/terraform.tfvars`에 별도로 확인한 개인 계정 번호와 현재 공인 IP를 입력한다.
변수, [상태와 계획 파일](https://developer.hashicorp.com/terraform/language/state/sensitive-data), kubeconfig는 Git에서 제외한다.

```hcl
personal_account_id = "<개인 계정 12자리>"
operator_cidr       = "<공인 IPv4>/32"
```

새 Bash에서 시작한다. 이후 명령은 같은 세션에서
실행한다. [호출 계정](https://docs.aws.amazon.com/cli/latest/reference/sts/get-caller-identity.html)
과 [Terraform 허용 계정](../.terraform-config/kubernetes-module/main.tf)이 일치해야 한다.

```bash
bash --noprofile --norc
```

```bash
set -euo pipefail
umask 077
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_WEB_IDENTITY_TOKEN_FILE AWS_ROLE_ARN AWS_ENDPOINT_URL
export AWS_PROFILE=personal AWS_DEFAULT_PROFILE=personal AWS_REGION=ap-northeast-2 AWS_PAGER=""
tf=.terraform-config/kubernetes-module
lab=kubernetes-lab
ctx=personal-kubernetes-lab
expected=$(awk -F'"' '/^personal_account_id[[:space:]]*=/ {print $2}' "$tf/terraform.tfvars")
account=$(aws --profile personal sts get-caller-identity --query Account --output text)
[[ "$expected" =~ ^[0-9]{12}$ && "$account" == "$expected" ]] || exit 1
mkdir -p .aws/.local
export KUBECONFIG="$PWD/.aws/.local/kubeconfig"
```

## 2. 인프라와 접근 권한

```bash
terraform -chdir="$tf" init
terraform -chdir="$tf" validate
terraform -chdir="$tf" plan -out=dev.tfplan
```

**비용 발생 구간** — 계획과 교체 대상을 확인하고 생성할 때만 적용한다. Jenkins의 홈 볼륨이 EC2 루트 디스크에 있어
AMI나 [초기화 코드](../.terraform-config/kubernetes-module/bootstrap.tftpl) 변경으로 인스턴스를 교체하면 설정과 이력이 사라진다.

```bash
terraform -chdir="$tf" apply dev.tfplan
aws --profile personal eks update-kubeconfig --name "$lab" --alias "$ctx" --kubeconfig "$KUBECONFIG"
kubectl --context "$ctx" get nodes
kubectl --context "$ctx" apply -f .aws/kube_config/bootstrap.yaml
kubectl --context "$ctx" -n kube-system get pods
```

- [EKS Access Entry](https://docs.aws.amazon.com/eks/latest/userguide/access-entries.html)
  가 [EC2 역할](../.terraform-config/kubernetes-module/main.tf)을 `kubernetes-lab:delivery` 그룹에
  연결한다. [RoleBinding](kube_config/bootstrap.yaml)은 `boot-helm`과 `boot-delivery`에만 적용한다. Secret 접근은 Helm 네임스페이스에만 허용한다.
- [애드온](../.terraform-config/kubernetes-module/main.tf)
  으로 [Metrics Server](https://docs.aws.amazon.com/eks/latest/userguide/metrics-server.html)
  와 [EBS CSI 드라이버](https://docs.aws.amazon.com/eks/latest/userguide/ebs-csi.html)를 설치한다. CSI
  컨트롤러에는 [Pod Identity](https://docs.aws.amazon.com/eks/latest/userguide/add-ons-iam.html)로 권한을 부여한다.

## 3. Jenkins 접속과 첫 빌드

인스턴스가 SSM에 등록된 뒤 세션을 연다.

```bash
instance=$(terraform -chdir="$tf" output -raw jenkins_instance_id)
aws --profile personal ssm start-session --target "$instance"
```

EC2 세션에서 초기화를 확인한다. 최초 비밀번호는 설치 화면에만 입력하고 출력이나 스크린샷을 공유하지 않는다.

```bash
sudo cloud-init status --wait
sudo systemctl status jenkins-agent --no-pager
sudo docker exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword
exit
```

다른 터미널에서 프로젝트 루트 기준으로 터널을 연다. `http://127.0.0.1:18082`로 접속해 관리자를 만들고 [Job 등록과 첫 빌드](../docs/07-jenkins-blue-green.md)를
마친다. 터널을 종료해도 EC2의 Jenkins는 계속 실행된다.

```bash
instance=$(terraform -chdir=.terraform-config/kubernetes-module output -raw jenkins_instance_id)
aws --profile personal --region ap-northeast-2 ssm start-session --target "$instance" \
  --document-name AWS-StartPortForwardingSession \
  --parameters '{"portNumber":["8080"],"localPortNumber":["18082"]}'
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

Jenkins Job을 비활성화하고 진행 중인 빌드를 종료한다. **아래 작업으로 앱 데이터, Jenkins 설정과 이미지가 삭제된다.** 1절에서 계정을 다시 확인하고 이 실습 소유의 리소스만 정리한다.

```bash
kubectl --context "$ctx" -n boot-lab get pvc --ignore-not-found
kubectl --context "$ctx" get pv
aws --profile personal ecr list-images --repository-name "$lab"
```

대상을 확인하고 네임스페이스를 삭제한다. [Delete 정책](https://kubernetes.io/docs/concepts/storage/persistent-volumes/#delete)에 따라 PV와 실제
EBS가 사라진 뒤에만 CSI 드라이버를 철거한다.

```bash
pv=$(kubectl --context "$ctx" -n boot-lab get pvc "$lab-data" --ignore-not-found -o jsonpath='{.spec.volumeName}')
kubectl --context "$ctx" delete -f .aws/kube_config/bootstrap.yaml --ignore-not-found
if [[ -n "$pv" ]]; then
  kubectl --context "$ctx" wait --for=delete "pv/$pv" --timeout=5m
fi
kubectl --context "$ctx" get pv
```

ECR은 `force_delete=false`다. 보관할 이미지가 없을 때만 아래 명령으로 이 저장소의 다이제스트를 삭제한다.

```bash
aws --profile personal ecr list-images --repository-name "$lab" \
  --query 'imageIds[].imageDigest' --output text | tr '\t' '\n' | sort -u |
while read -r digest; do
  [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || continue
  aws --profile personal ecr batch-delete-image --repository-name "$lab" --image-ids imageDigest="$digest"
done
aws --profile personal ecr list-images --repository-name "$lab"
terraform -chdir="$tf" plan -destroy -out=destroy.tfplan
```

삭제 계획을 확인하고 실행한다. 이후 EKS, EC2 두 대, EBS, ECR과 VPC가 정리됐는지 확인한다.

```bash
terraform -chdir="$tf" apply destroy.tfplan
terraform -chdir="$tf" state list
exit
```
