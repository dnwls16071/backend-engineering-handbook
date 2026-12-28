# Pod와 Deployment 80:20 핵심 정리

## 1. 본질과 핵심 메커니즘 (Core 20%)

- **요청 추적** — 같은 이미지로 띄운 여러 Pod 중 어느 인스턴스가 응답했는지 `GET /pod`로 확인한다.
- **교체
  단위** — [Deployment](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/workloads/controllers/deployment.md)
  가 ReplicaSet을 관리하고 ReplicaSet이 Pod 수를 맞춘다. 컨테이너 재시작은 Pod UID를
  유지하고, [Pod 교체](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/workloads/pods/pod-lifecycle.md)
  는 새 UID를 만든다.
- **실행
  순서** — [스케줄러](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/scheduling-eviction/kube-scheduler.md)
  가 노드를 정하면 해당
  노드의 [kubelet이 런타임에 컨테이너 생성을 요청한다](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/contribute/style/diagram-guide.md).

![Deployment와 ReplicaSet이 Pod를 만들고 스케줄러와 kubelet이 실행한다. 컨테이너 재시작 시 UID는 유지되고 교체 시 바뀐다.](../images/01-pod-lifecycle.png)

## 2. 실무·구현의 80%를 차지하는 핵심 패턴 (Essential Patterns)

**① 이름 주입** — [컨테이너 설정](../.aws/kube_config/base/kubernetes-lab.yaml)
에서 [Downward API](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/tasks/inject-data-application/environment-variable-expose-pod-information.md)
로 이름을 전달한다. [PodContext](../src/main/kotlin/io/github/dnwls16071/kubernetes/pod/PodContext.kt)가 한 번
읽고 [컨트롤러](../src/main/kotlin/io/github/dnwls16071/kubernetes/pod/PodInfoController.kt)가 재사용한다.

```yaml
env:
  - name: POD_NAME
    valueFrom:
      fieldRef:
        fieldPath: metadata.name
```

**② 같은 Pod에서 대조** — [공통 준비](../README.md) 후 복제본 한 개로 시작한다. 롤아웃이 끝나면 준비된 Pod의 이름과 응답을 대조한다.

```sh
kubectl --context=docker-desktop -n boot-lab apply -k .aws/kube_config/overlays/local
kubectl --context=docker-desktop -n boot-lab rollout status deployment/kubernetes-lab
pod=$(kubectl --context=docker-desktop -n boot-lab get pods \
  -l app.kubernetes.io/name=kubernetes-lab -o jsonpath='{.items[0].metadata.name}')
echo "$pod"
kubectl --context=docker-desktop -n boot-lab exec "$pod" -- printenv POD_NAME
kubectl --context=docker-desktop get --raw \
  "/api/v1/namespaces/boot-lab/pods/http:${pod}:8080/proxy/pod"
# {"name":"kubernetes-lab-…","message":"Hello from Kubernetes","secretConfigured":true}
```

`$pod`, `POD_NAME`, 응답의 `name`이 모두 같아야 한다. 복제본이 여럿이면 비교할 Pod를 직접 지정한다.

## 3. 장애의 80%를 유발하는 함정과 트러블슈팅 (Critical 20% Pitfalls)

| 증상                    | 먼저 볼 것                            | 조치                                                                                                                                                          |
|-------------------------|---------------------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `ErrImageNeverPull`     | `describe pod`의 Events와 이미지 태그 | [로컬 이미지](https://kubernetes.io/docs/concepts/containers/images/)를 노드가 쓰는 Docker에 다시 빌드한다.                                                   |
| 응답이 `local`          | 실행 중인 Pod의 `POD_NAME`            | [기본값](https://docs.spring.io/spring-framework/reference/core/beans/annotation-config/value-annotations.html)이 쓰였다. Pod 템플릿의 `fieldRef`를 복구한다. |
| `Running`인데 연결 거부 | `logs`에서 앱 기동 완료 여부          | [readiness](03-probe.md)로 준비 전에 들어오는 요청을 막는다.                                                                                                  |

## 4. 의도적으로 배제한 80%와 확장 포인트 (Out of Scope & Next)

- 단순 식별에는 별도 API 클라이언트와 서비스 계정 권한이 필요 없다. 이름이 재사용돼 장애 이력이 섞일 때 [
  `metadata.uid`](https://kubernetes.io/docs/concepts/workloads/pods/downward-api/)도 로그에 남긴다.

> Context7 · Kubernetes
> 1.32 [Pod 필드 주입](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/tasks/inject-data-application/environment-variable-expose-pod-information.md) · [Pod 수명과 교체](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/workloads/pods/pod-lifecycle.md)
