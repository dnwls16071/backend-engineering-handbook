# Kubernetes · Amazon EKS

서울 리전의 전용 VPC에서 EC2의 Jenkins가 Spring Boot 앱을 빌드하고 ECR에 올린다. Jenkins에서 `DEPLOY_TOOL`로 Helm 또는 Kustomize를 선택한다. 한 빌드는 선택한
네임스페이스의 대기 슬롯에만 배포하고, 검증 후 Service 대상을 전환한다.

**시작
순서** — [AWS 구성과 정리](.aws/README.md) → [Jenkins 첫 빌드](docs/07-jenkins-blue-green.md) → [실습용 앱 배포](.aws/README.md#4-실습용-앱-배포) → [HTTP 요청](http/pod.http).
Terraform 적용부터 삭제까지 EKS, EC2, EBS, 공인 IPv4 등 비용이 발생한다.

| 네임스페이스    | 담당                                                                                     | 확인할 결과                                            |
|-----------------|------------------------------------------------------------------------------------------|--------------------------------------------------------|
| `boot-helm`     | [Helm](deploy/helm/pod-api)                                                              | `DEPLOY_TOOL=HELM` · `blue` 또는 `green`               |
| `boot-delivery` | [Jenkinsfile](Jenkinsfile)과 [Kustomize](deploy/kustomize)                               | `DEPLOY_TOOL=KUSTOMIZE` (기본값) · `blue` 또는 `green` |
| `boot-lab`      | 운영자가 같은 이미지로 [dev 설정](.aws/kube_config/overlays/dev/kustomization.yaml) 적용 | `Hello from Amazon EKS`, `secretConfigured=true`       |

## 리소스 실습

![EKS에서 Service, Pod, 설정 주입, EBS와 HPA가 연결되는 흐름](images/resource-flow.png)

[공통 준비](.aws/README.md)의 1~4절을 마친 뒤 같은 셸에서 실행한다. 자동 배포와 리소스 실습을 분리해 실습 중인 Pod의 상태를 유지한다.

1. [Pod와 Deployment](docs/01-pod.md)
2. [Naming, Labels, Selector와 Service](docs/02-naming-labels-selector.md)
3. [Probe](docs/03-probe.md)
4. [ConfigMap과 Secret](docs/04-configmap-secret.md)
5. [PV/PVC, Deployment, Service와 HPA](docs/05-storage-and-scaling.md)

## 배포 실습

두 도구를 비교할 때는 `HELM`으로 먼저 실행하고 다음 빌드에서 `KUSTOMIZE`를 선택한다. 각 환경의 최초 슬롯은 `blue`이며 자동 빌드는 `KUSTOMIZE`를 사용한다.

6. [Helm과 Kustomize의 역할과 트레이드오프](docs/06-helm-kustomize.md)
7. [Jenkins 자동 배포와 Blue/Green 전환·복구](docs/07-jenkins-blue-green.md)

## EKS 요청 확인

프로젝트 루트에서 [pod.http](http/pod.http) 상단의 원하는 명령을 실행한다. `18083`은 Kustomize, `18084`는 Helm, `18081`은 리소스 실습용 앱이다.
[포트 포워딩](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_port-forward/)은 선택된 Pod 하나에 연결된다. 전환 직후에는 다시
연결하거나 [Service 프록시](docs/07-jenkins-blue-green.md)로 확인한다.
