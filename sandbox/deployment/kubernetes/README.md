# Kubernetes · Amazon EKS

개인 AWS 계정의 서울 리전에서 Jenkins가 인프라 변경과 Spring Boot 배포를 관리한다. **최초 한 번** 로컬 `personal` 프로필로 Jenkins 실행 환경을 만든다. 이후 Git 변경
감지, Terraform 계획과 승인, 앱 배포는 Jenkins에서 진행한다.

![최초 구축, Jenkins의 변경 감지와 승인, EKS Blue/Green 전환 및 복구](images/07-jenkins-blue-green.png)

## 실행 순서

1. [AWS 구성 1~3절](.aws/README.md)에서 [bootstrap-module](.terraform-config/bootstrap-module)을 적용하고 SSM으로 Jenkins에 접속한다.
2. [Jenkins Job 2개](docs/07-jenkins-blue-green.md)를 등록한다. `kubernetes-infra`에서 먼저 `PLAN`으로 확인한 뒤 `APPLY`를 실행하고 새 계획을
   승인한다.
3. [인프라 Job](Jenkinsfile.infra)이 EKS·ECR과 클러스터 권한을 준비하고 [배포 Job](Jenkinsfile)을 호출한다. 최초 슬롯은 `blue`
   다. [HTTP 요청](http/pod.http)으로 확인한다.
4. [리소스 실습](.aws/README.md#4-실습용-앱-배포)이 필요할 때만 `boot-lab`에 같은 이미지를 적용한다.
5. 종료할 때 [두 단계로 정리](.aws/README.md#6-실습-종료)한다. **Jenkins의 `DESTROY` 후에도 EC2 3대와 관련 비용이 남는다.**

## main에 푸시하면

| 변경 범위                                                                                      | [Jenkins 폴링](https://www.jenkins.io/doc/book/pipeline/syntax/#triggers) 후 동작 |
|------------------------------------------------------------------------------------------------|-----------------------------------------------------------------------------------|
| `.jenkins/`, `.terraform-config/bootstrap-module/`                                             | 로컬에서 검토·적용할 변경으로 표시                                                |
| `.terraform-config/kubernetes-module/`, `Jenkinsfile.infra`, `.aws/kube_config/bootstrap.yaml` | `PLAN`만 실행. 앱 변경이 함께 있어도 승인된 `APPLY`까지 보류                      |
| `src/`, Gradle 빌드 파일, `Dockerfile`, `.dockerignore`, `deploy/`, `Jenkinsfile`              | 적용된 인프라와 일치하면 Kustomize로 자동 배포                                    |
| 문서·이미지, 다른 프로젝트, `boot-lab` 전용 base·overlay                                       | 자동 배포 생략                                                                    |

여러 범위가 함께 바뀌면 위에서부터 먼저 일치하는 규칙을 적용한다. 수동 실행과 자동 실행의 차이는 [파이프라인 실습](docs/07-jenkins-blue-green.md)에서 확인한다.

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
