# Naming, Labels, Selector와 Service 80:20 핵심 정리

## 1. 본질과 핵심 메커니즘 (Core 20%)

- **호출 주소** — 같은 네임스페이스에서 `http://kubernetes-lab/pod`를 호출한다. Pod가
  교체돼도 [Service 이름](https://kubernetes.io/docs/concepts/services-networking/dns-pod-service/)은 유지된다.
- **대상 선택** — [Deployment](../.aws/kube_config/base/kubernetes-lab.yaml)는 `app.kubernetes.io/name=kubernetes-lab`으로 복제본을
  관리한다. [Service](../.aws/kube_config/base/kubernetes-lab.yaml)는 여기에 `track=stable`까지 요구한다. Service는 Pod의
  `metadata.name`과
  무관하게 [Pod 라벨](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/overview/working-with-objects/labels.md)
  로 요청 대상을 고른다.
- **요청
  경로** — [kube-proxy](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/reference/networking/virtual-ips.md)
  가 Service와 EndpointSlice의 변경을 노드 규칙에 반영한다. 그림은 클러스터 내부 요청이며 아래 실습은 API 서버 프록시로 대상을 확인한다.

![track이 stable인 준비된 Pod로 ClusterIP 요청을 전달한다. canary로 바꾸면 Pod는 살아 있지만 EndpointSlice에서 빠진다.](../images/02-service-selector.png)

## 2. 실무·구현의 80%를 차지하는 핵심 패턴 (Essential Patterns)

**① 포트
연결** — [Service 포트](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/services-networking/service.md)
`80` → `targetPort: http` → Pod의 `http: 8080`. [1단계](01-pod.md) 앱 기동 후 Service 프록시로 응답을 확인한다.

```sh
kubectl --context=docker-desktop -n boot-lab apply -k .aws/kube_config/overlays/local
app=app.kubernetes.io/name=kubernetes-lab
pod=$(kubectl --context=docker-desktop -n boot-lab get pod -l "$app" \
  -o jsonpath='{.items[0].metadata.name}')
svc=/api/v1/namespaces/boot-lab/services/http:kubernetes-lab:http/proxy/pod
kubectl --context=docker-desktop get --raw "$svc"
```

**② 요청 대상에서만 제외** — 복제본 한 개에서 `track`을 바꾸면 잠시 서비스가 중단된다. 라벨 변경 후 조회를
반복해 [EndpointSlice](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/services-networking/endpoint-slices.md)
의 `ENDPOINTS`가 비었는지 확인한다.

```sh
kubectl --context=docker-desktop -n boot-lab label pod "$pod" track=canary --overwrite
kubectl --context=docker-desktop -n boot-lab get endpointslices \
  -l kubernetes.io/service-name=kubernetes-lab
kubectl --context=docker-desktop get --raw \
  "/api/v1/namespaces/boot-lab/pods/http:${pod}:8080/proxy/pod"
kubectl --context=docker-desktop get --raw "$svc"  # ServiceUnavailable 예상
```

**복구** — 같은 Pod에 `stable`을 되돌리고 Service 응답의 `name`을 비교한다.

```sh
kubectl --context=docker-desktop -n boot-lab label pod "$pod" track=stable --overwrite
kubectl --context=docker-desktop get --raw "$svc"  # 반영 후 같은 이름
```

## 3. 장애의 80%를 유발하는 함정과 트러블슈팅 (Critical 20% Pitfalls)

| 증상                        | 진단                                    | 조치                                                                                           |
|-----------------------------|-----------------------------------------|------------------------------------------------------------------------------------------------|
| 직접 호출 성공, 대상 0개    | Service selector와 Pod 라벨 비교        | [Pod 템플릿](../.aws/kube_config/base/kubernetes-lab.yaml)의 라벨을 고쳐 교체 후에도 유지한다. |
| 대상은 있지만 `ready=false` | 종료 중인지, 준비 검사 실패인지 확인    | [3단계](03-probe.md)에서 검사 경로와 이벤트를 대조한다.                                        |
| `ready=true`인데 연결 거부  | `targetPort`와 앱의 실제 수신 포트 비교 | 이름 `http`와 수신 포트 `8080`을 맞춘다.                                                       |

## 4. 의도적으로 배제한 80%와 확장 포인트 (Out of Scope & Next)

- 내부 호출에는 ClusterIP로 충분하다. 외부 도메인과 경로별 분기가
  필요해지면 [Gateway API](https://kubernetes.io/docs/concepts/services-networking/gateway/)를 검토한다.

> Context7 · Kubernetes
> 1.32 [셀렉터의 AND 조건](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/overview/working-with-objects/labels.md) · [이름 있는 포트](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/services-networking/service.md)
