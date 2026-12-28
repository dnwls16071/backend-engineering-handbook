# Spring Boot로 실습하는 Kubernetes

| 순서 | 실습                                                                    | 확인할 결과                                                                      |
|------|-------------------------------------------------------------------------|----------------------------------------------------------------------------------|
| 1    | [Pod와 Deployment](docs/01-pod.md)                                      | `GET /pod`의 이름과 실제 요청을 받은 Pod 이름이 같다.                            |
| 2    | [Naming, Labels, Selector와 Service](docs/02-naming-labels-selector.md) | `track`만 바꾸면 Pod는 살아 있고 Service 대상에서 빠진다.                        |
| 3    | [Probe](docs/03-probe.md)                                               | readiness 실패 시 새 Pod의 `READY`는 `0/1`, `RESTARTS`는 0이다.                  |
| 4    | [ConfigMap과 Secret](docs/04-configmap-secret.md)                       | 설정 변경 전후에 어느 Pod부터 새 값을 읽는지 확인한다.                           |
| 5    | [PV/PVC, Deployment, Service와 HPA](docs/05-storage-and-scaling.md)     | Pod가 교체돼도 파일이 남고 부하에 따라 요청을 받을 Pod 수가 달라진다.            |
| 6    | [Helm과 Kustomize](docs/06-helm-kustomize.md)                           | 같은 이미지를 Helm으로 검증한 뒤 Kustomize로 Blue에 배포한다.                    |
| 7    | [Jenkins Blue/Green 자동 배포](docs/07-jenkins-blue-green.md)           | 대기 색상을 검증하고 Service를 전환한다. 실패를 주입하면 직전 색상으로 복구된다. |

![실선은 Job에서 Service를 거쳐 Pod로 가는 요청, 점선은 복제 수 조절과 환경 변수 주입, 볼륨 연결](images/resource-flow.png)

[공통 매니페스트](.aws/kube_config/base/kubernetes-lab.yaml)의 Docker Desktop 구성
기준 · [Kubernetes 공식 아이콘](https://github.com/kubernetes/community/tree/main/icons)

## 환경별 배포

1~5단계는 Docker Desktop의 `boot-lab`에서 진행한다. 공통 YAML에 앱과 실습 리소스를 함께 정의하고
[Kustomize](https://kubernetes.io/docs/tasks/manage-kubernetes-objects/kustomization/)로 환경별 차이만 적용한다.

| 환경                                                                         | 설정                                  | 적용 범위                                                             |
|------------------------------------------------------------------------------|---------------------------------------|-----------------------------------------------------------------------|
| [local · Docker Desktop](.aws/kube_config/overlays/local/kustomization.yaml) | 로컬 이미지, `Never`                  | 앱, ConfigMap, Secret 참조, Probe, Service, PVC, HPA, 일시 중지된 Job |
| [dev · Amazon EKS](.aws/kube_config/overlays/dev/kustomization.yaml)         | ECR 이미지 다이제스트, `IfNotPresent` | 앱, ConfigMap, Secret 참조, Probe, Service                            |

`dev`는 AWS CLI의 `personal` 프로필로만 배포한다. [Terraform 구성](.aws/eks_config/dev/main.tf)과 [배포·검증·정리 방법](.aws/README.md)을 참고한다.

6~7단계는 Docker Desktop에서 독립적으로 진행한다. [Helm Chart](deploy/helm/pod-api)는 `boot-helm`,
[Blue/Green 설정](deploy/kustomize)은 `boot-delivery`에 배포한다. [Jenkins 실행 환경](ci/jenkins/compose.yaml)과
[Jenkinsfile](Jenkinsfile)은 이 프로젝트에 있다. EKS를 생성할 필요가 없다.

## 공통 준비

- `sandbox/deployment/kubernetes`에서 순서대로 실행한다. 검증 환경은 macOS ARM64, JDK 25, Spring Boot
  4.2.1, [Docker Desktop](https://docs.docker.com/desktop/use-desktop/kubernetes/) 4.43.1 단일 노드, Kubernetes 1.32.2,
  kubectl 1.33.3이다.
- 모든 명령에 [컨텍스트](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_options/)를 지정한다. 기본 컨텍스트와 AWS 프로필은 그대로
  둔다.

```sh
export JAVA_HOME=$(/usr/libexec/java_home -v 25)
./gradlew test bootJar
docker --context desktop-linux build -t kubernetes-lab:local .
kubectl --context=docker-desktop get nodes
if ns=$(kubectl --context=docker-desktop get namespace boot-lab --ignore-not-found -o name) && [ -z "$ns" ]; then
  kubectl --context=docker-desktop create namespace boot-lab
fi
if secret=$(kubectl --context=docker-desktop -n boot-lab get secret kubernetes-lab-secret --ignore-not-found -o name) && [ -z "$secret" ]; then
  openssl rand -hex 24 | kubectl --context=docker-desktop -n boot-lab \
    create secret generic kubernetes-lab-secret --from-file=token=/dev/stdin
fi
kubectl --context=docker-desktop -n boot-lab apply -k .aws/kube_config/overlays/local
kubectl --context=docker-desktop -n boot-lab rollout status deployment/kubernetes-lab
```

[로컬 이미지](https://kubernetes.io/docs/concepts/containers/images/)를 같은 태그로 다시 빌드했다면
`kubectl --context=docker-desktop -n boot-lab rollout restart deployment/kubernetes-lab`으로
교체한다. [부하 Job](https://kubernetes.io/docs/concepts/workloads/controllers/job/#suspending-a-job)은 5단계에서 직접 재개한다.

## 환경별 Pod 요청

프로젝트 루트에서 대상 환경의 [포트 포워딩](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_port-forward/) 명령만 실행한다. 터미널을
열어 둔 채 [pod.http](http/pod.http)에서 해당 환경의 요청을 실행하고, 확인이 끝나면 Ctrl+C로 종료한다.

**local · Docker Desktop**

```sh
kubectl --context docker-desktop -n boot-lab port-forward svc/kubernetes-lab 18080:80
```

**dev · Amazon EKS** — [개인 계정과 전용 kubeconfig](.aws/README.md)를 확인한 뒤 실행한다.

```sh
AWS_PROFILE=personal .aws/.local/bin/kubectl --kubeconfig .aws/.local/kubeconfig \
  --context personal-kubernetes-lab -n boot-lab port-forward svc/kubernetes-lab 18081:80
```

## 실습 중지와 재시작

[부하 Job과 HPA](.aws/kube_config/base/kubernetes-lab.yaml)를 먼저
정리하고 [복제 수](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_scale/)를 0으로 줄인다. PVC와 Secret은 유지한다. 부하 실험만
반복하려면 Job 삭제 후 공통 준비의 `apply -k` 명령만 다시 실행한다.

```sh
kubectl --context=docker-desktop -n boot-lab delete job kubernetes-lab-load --ignore-not-found
kubectl --context=docker-desktop -n boot-lab delete hpa kubernetes-lab --ignore-not-found
kubectl --context=docker-desktop -n boot-lab scale deployment/kubernetes-lab --replicas=0
# 재시작할 때는 아래 명령으로 복제 수를 복구한 후 공통 준비의 apply -k를 다시 실행한다.
# kubectl --context=docker-desktop -n boot-lab scale deployment/kubernetes-lab --replicas=1
```
