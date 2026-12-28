# Helm과 Kustomize 80:20 핵심 정리

## 1. 본질과 핵심 메커니즘 (Core 20%)

같은 Spring Boot 이미지를 두 번 배포한다. **Helm으로 먼저 실행 가능성을 확인하고, Kustomize로 트래픽을 받을 Pod를 준비한다.** 두 도구가 같은 리소스를 덮어쓰지 않도록 네임스페이스를
분리했다.

| 선택 기준   | [Helm 3](https://helm.sh/docs/v3/topics/charts/)                      | [Kustomize](https://kubernetes.io/docs/tasks/manage-kubernetes-objects/kustomization/) |
|-------------|-----------------------------------------------------------------------|----------------------------------------------------------------------------------------|
| 변경 단위   | Chart 템플릿에 values를 넣어 릴리스 생성                              | 일반 YAML에 이름·레이블·이미지 등 차이만 합성                                          |
| 장점        | 팀에 배포할 패키지와 설정 인터페이스를 버전으로 관리                  | 기본 YAML과 환경별 변경을 코드 리뷰에서 비교하기 쉬움                                  |
| 비용        | 템플릿 분기가 많아지면 렌더링 결과까지 확인해야 함                    | 패치가 많아지면 적용 순서와 대상 추적이 어려움                                         |
| 복구        | [릴리스 리비전으로 복귀](https://helm.sh/docs/v3/helm/helm_rollback/) | 이전 선언을 재적용하거나 이번 실습처럼 Service 선택자를 복구                           |
| 이 프로젝트 | `boot-helm`에서 릴리스 하나 검증                                      | `boot-delivery`에서 Blue와 Green을 독립적으로 관리                                     |

## 2. 실무·구현의 80%를 차지하는 핵심 패턴 (Essential Patterns)

프로젝트 루트에서 실행한다. Docker Desktop, JDK 25, kubectl, Helm 3이 필요하다. 검증 환경은 Helm 3.18.6, kubectl 1.33.3, Kubernetes 1.32.2다. 이
Mac에서는 `ci/jenkins/bin`에 Helm을 두었다. 다른 환경에서는 [Helm 설치 안내](https://helm.sh/docs/v3/intro/install/)를 따른다.

**① Helm으로 검증용 릴리스 배포**

```sh
export PATH="$PWD/ci/jenkins/bin:$PATH"
export JAVA_HOME=$(/usr/libexec/java_home -v 25)
./gradlew clean test bootJar
docker --context desktop-linux build -t kubernetes-lab:local .
helm lint deploy/helm/pod-api
helm upgrade --install pod-api deploy/helm/pod-api \
  --kube-context docker-desktop -n boot-helm --create-namespace --atomic --wait --timeout 3m
kubectl --context docker-desktop get --raw /api/v1/namespaces/boot-helm/services/http:pod-api:http/proxy/pod
```

[values.yaml](../deploy/helm/pod-api/values.yaml)의 태그는 `local`
이다. [템플릿](../deploy/helm/pod-api/templates/deployment.yaml)은 Pod 레이블을 `APP_MESSAGE`로 전달한다. 응답에서 `message`가 `helm`인지
확인한다. [`--atomic`](https://helm.sh/docs/v3/helm/helm_upgrade/)은 업그레이드 자체가 실패했을 때 적용된다. 이후 별도로 호출한 HTTP 검사까지 되돌려 주지는 않는다.

**② Kustomize로 최초 Blue 배포**

아래는 빈 실습 환경에서만 실행한다. Jenkins가 이미 배포한 환경에서는 ③의 조회만 수행한다.

```sh
kubectl --context docker-desktop create namespace boot-delivery
kubectl --context docker-desktop -n boot-delivery apply -k deploy/kustomize/blue
kubectl --context docker-desktop -n boot-delivery rollout status deployment/pod-api-blue --timeout=180s
kubectl --context docker-desktop get --raw /api/v1/namespaces/boot-delivery/services/http:pod-api-blue:http/proxy/pod
```

`message`가 `blue`일 때만 [고정 Service](../deploy/kustomize/active.yaml)를 한 번 생성한다. 이후 [Jenkins](07-jenkins-blue-green.md)가
대기 색상을 배포한다.

```sh
kubectl --context docker-desktop -n boot-delivery create -f deploy/kustomize/active.yaml
```

**③ 실제 대상 확인**

```sh
helm history pod-api --kube-context docker-desktop -n boot-helm
kubectl --context docker-desktop -n boot-delivery get pods -L slot
kubectl --context docker-desktop -n boot-delivery get svc pod-api -o jsonpath='{.spec.selector.slot}{"\n"}'
kubectl --context docker-desktop get --raw /api/v1/namespaces/boot-delivery/services/http:pod-api:http/proxy/pod
```

고정 Service의 `slot`, 응답의 `message`, 응답한 Pod의 레이블이 일치해야 한다. 이 실습에는 Secret을 주입하지 않아 `secretConfigured: false`가 정상이다.

## 3. 장애의 80%를 유발하는 함정과 트러블슈팅 (Critical 20% Pitfalls)

- **`ErrImageNeverPull`** — Docker Desktop에서 해당 태그가 보이는지 확인한다. Jenkins는 같은 태그로 덮어쓰지 않고 빌드마다 새 태그를 할당한다.
- **두 색상에 동시에 요청 전달** — [Blue](../deploy/kustomize/blue/kustomization.yaml)
  와 [Green](../deploy/kustomize/green/kustomization.yaml)의 `includeSelectors`와 `slot`을 비교한다.
  `kubectl kustomize deploy/kustomize/green`으로 실제 선택자를 확인한다.
- **재배포 직후 Blue로 되돌아감** — 고정 Service를 매 빌드마다 `apply`하면 초기값이 다시 적용된다. 색상별 Service와 배포 전환용 Service를 분리한다.

## 4. 의도적으로 배제한 80%와 확장 포인트 (Out of Scope & Next)

여러 팀이 동일한 패키지를 설치하고 업그레이드해야 하면 Helm을, 팀이 소유한 YAML에서 환경별 차이가 작으면 Kustomize를 우선 검토한다. 이 실습은 비교를 위해 두 단계를 연결했다. 기존
`boot-lab`의 PVC·HPA와 AWS 리소스는 사용하지 않는다.
