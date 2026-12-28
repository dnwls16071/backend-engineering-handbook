# Kubernetes Probe 80:20 핵심 정리

## 1. 본질과 핵심 메커니즘 (Core 20%)

- **판단 기준** — 지금 요청을 받아도 되는지와 컨테이너를 재시작해야 하는지를 분리한다.
- **검사 순서** —
  kubelet은 [startup 성공 후](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/workloads/pods/pod-lifecycle.md)
  readiness와 liveness를 각각 실행한다. 이
  앱은 [Actuator](https://docs.spring.io/spring-boot/4.2/reference/actuator/endpoints.html#actuator.endpoints.kubernetes-probes)
  를 앱과 같은 `http` 포트에 노출한다.

![startup 성공 후 readiness와 liveness가 독립적으로 동작한다. 준비 검사 실패는 요청 제외, 기동이나 생존 검사 실패는 컨테이너 재시작으로 이어진다.](../images/03-probe-lifecycle.png)

## 2. 실무·구현의 80%를 차지하는 핵심 패턴 (Essential Patterns)

**① 기동 여유와 장애 감지 분리** — [현재 설정](../.aws/kube_config/base/kubernetes-lab.yaml)은 모두 `timeoutSeconds: 2`다. 주기와 연속 실패 횟수의 곱은
대략적인 판단 시간이다.

| 검사      | `/actuator/health` 하위 경로 | 주기 × 실패 횟수 | 임계치 도달 시               |
|-----------|------------------------------|------------------|------------------------------|
| startup   | `/liveness`                  | 2초 × 45         | 기동 실패로 컨테이너 재시작  |
| readiness | `/readiness`                 | 3초 × 2          | Ready 해제, 일반 요청 제외   |
| liveness  | `/liveness`                  | 10초 × 3         | 같은 Pod에서 컨테이너 재시작 |

**② 준비 검사만
실패시키기** — [Pod 템플릿 변경](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/workloads/controllers/deployment.md)
으로 새 Pod가 생긴다. 새 Pod가 기동한 뒤 아래 조회 두 개를 반복한다.

```sh
kubectl --context=docker-desktop -n boot-lab apply -k .aws/kube_config/overlays/local
kubectl --context=docker-desktop -n boot-lab rollout status deployment/kubernetes-lab
kubectl --context=docker-desktop -n boot-lab patch deployment kubernetes-lab \
  --type=json -p='[{"op":"replace",
  "path":"/spec/template/spec/containers/0/readinessProbe/httpGet/path",
  "value":"/missing"}]'
kubectl --context=docker-desktop -n boot-lab get pods -l app.kubernetes.io/name=kubernetes-lab
kubectl --context=docker-desktop -n boot-lab get endpointslices \
  -l kubernetes.io/service-name=kubernetes-lab \
  -o jsonpath='{range .items[*].endpoints[*]}{.targetRef.name}{" "}{.conditions.ready}{"\n"}{end}'
```

기존 Pod는 `true`로 요청을 받는다. 새 Pod는 `false`, `READY 0/1`, `RESTARTS 0`이다. **복구 후** 롤아웃 완료를 기다린다.

```sh
kubectl --context=docker-desktop -n boot-lab apply -k .aws/kube_config/overlays/local
kubectl --context=docker-desktop -n boot-lab rollout status deployment/kubernetes-lab
```

## 3. 장애의 80%를 유발하는 함정과 트러블슈팅 (Critical 20% Pitfalls)

| 증상                     | `describe pod` 이벤트                       | 조치                                                                                                                                              |
|--------------------------|---------------------------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------|
| 기동 중 재시작 반복      | `Startup probe failed`                      | 포트와 경로 확인 후 가장 느린 기동 시간에 여유를 둔다.                                                                                            |
| 배포 정체                | `Readiness probe failed`, HTTP 404          | [애플리케이션 설정](../src/main/resources/application.yaml)과 경로를 맞춘다.                                                                      |
| DB 장애 때 전 Pod 재시작 | `Liveness probe failed`와 DB 오류 동시 발생 | [공유 의존성](https://docs.spring.io/spring-boot/4.2/reference/actuator/endpoints.html#actuator.endpoints.kubernetes-probes)을 liveness에서 뺀다. |

## 4. 의도적으로 배제한 80%와 확장 포인트 (Out of Scope & Next)

- 기본 HTTP 검사로 시작한다. 관리 포트만 정상이고 실제 요청이
  실패한다면 [앱 포트에 검사 경로](https://docs.spring.io/spring-boot/4.2/reference/actuator/endpoints.html#actuator.endpoints.kubernetes-probes)
  를 추가한다.

> Context7 · Kubernetes
> 1.32 [검사 순서와 실패 처리](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/workloads/pods/pod-lifecycle.md) · [느린 기동 보호](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/tasks/configure-pod-container/configure-liveness-readiness-startup-probes.md)
