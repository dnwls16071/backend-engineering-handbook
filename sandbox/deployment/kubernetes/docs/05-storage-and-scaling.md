# PV/PVC, Deployment, Service와 HPA 80:20 핵심 정리

## 1. 본질과 핵심 메커니즘 (Core 20%)

**저장소** — 새 Pod도 같은 [PVC](../.aws/kube_config/base/kubernetes-lab.yaml)를 [
`/data`에 마운트](../.aws/kube_config/base/kubernetes-lab.yaml)
해 [PV](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/storage/persistent-volumes.md)
의 파일을 읽는다.

![교체 전 Pod가 기록한 이름을 새 Pod가 같은 PVC와 PV를 통해 읽는다.](../images/05-volume-persistence.png)

**[롤링 업데이트](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/workloads/controllers/deployment.md)** —
기본 전략에서 복제본이 하나면 새 Pod가 준비될 때까지 기존 Pod가 [Service](../.aws/kube_config/base/kubernetes-lab.yaml)의 요청을 받는다.

![템플릿 변경으로 새 ReplicaSet이 생긴다. 새 Pod가 가용 상태가 되면 기존 ReplicaSet의 복제 수를 0으로 줄인다.](../images/05-rolling-update.png)

**자동 확장** — [HPA](../.aws/kube_config/base/kubernetes-lab.yaml)
가 [CPU 지표](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/tasks/debug/debug-cluster/resource-metrics-pipeline.md)
로 목표를 1~3개로 조절한다. 실제 요청
대상은 [EndpointSlice의 ready](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/services-networking/endpoint-slices.md)
로 확인한다.

![단일 노드에서 부하 시작 62초 후 목표 2개 중 1개만 준비됐다. 요청 가능한 Pod는 69초에 2개, 184초에 다시 1개였다.](../images/05-hpa-scaling.png)

## 2. 실무·구현의 80%를 차지하는 핵심 패턴 (Essential Patterns)

**① Pod 교체 전후 비교** — [4단계 Secret](04-configmap-secret.md)과 복제본 한 개로 시작한다. 공통 설정을 다시 적용하면 다음에 생성되는 Pod가
`Hello from Kubernetes`를 읽는다. PVC의 `STATUS`가 `Bound`이고 `VOLUME`에 PV 이름이 보이면 실습용 `first-pod`를 덮어쓴다.

```sh
kubectl --context=docker-desktop -n boot-lab apply -k .aws/kube_config/overlays/local
kubectl --context=docker-desktop -n boot-lab rollout status deployment/kubernetes-lab
kubectl --context=docker-desktop -n boot-lab get pvc kubernetes-lab-data
kubectl --context=docker-desktop -n boot-lab exec deployment/kubernetes-lab -- \
  sh -ec 'echo "$POD_NAME" > /data/first-pod'
kubectl --context=docker-desktop -n boot-lab rollout restart deployment/kubernetes-lab
kubectl --context=docker-desktop -n boot-lab rollout status deployment/kubernetes-lab
kubectl --context=docker-desktop -n boot-lab exec deployment/kubernetes-lab -- \
  sh -ec 'echo "$POD_NAME" && cat /data/first-pod'  # 새 이름, 이전 이름
```

**② 확장과 트래픽 투입 비교** — 이 앱의 [CPU 요청량](../.aws/kube_config/base/kubernetes-lab.yaml) `100m` × 목표 평균 `60%` = Pod당 `60m`다.
CPU 상한은 `1`이다. `top`에 수치가 보이면 [120초 부하](../.aws/kube_config/base/kubernetes-lab.yaml)를 시작한다. 완료된
Job은 [삭제 후 다시 적용](../README.md)한다.

```sh
kubectl --context=docker-desktop -n boot-lab top pods
kubectl --context=docker-desktop -n boot-lab apply -k .aws/kube_config/overlays/local
kubectl --context=docker-desktop -n boot-lab patch job kubernetes-lab-load \
  --type=merge -p '{"spec":{"suspend":false}}'
# 아래 두 명령을 반복해 TARGETS, READY, 요청 가능한 Pod를 비교한다.
kubectl --context=docker-desktop -n boot-lab get hpa/kubernetes-lab deployment/kubernetes-lab
kubectl --context=docker-desktop -n boot-lab get endpointslices \
  -l kubernetes.io/service-name=kubernetes-lab \
  -o jsonpath='{range .items[*].endpoints[*]}{.targetRef.name}{" "}{.conditions.ready}{"\n"}{end}'
```

시간은 [Job 재개](https://kubernetes.io/docs/concepts/workloads/controllers/job/#suspending-a-job) 후 부하 시작
기준이다. [축소 안정화 구간](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/tasks/run-application/horizontal-pod-autoscale.md)
은 60초이며 실제 시점은 부하와 지표 수집 주기에 따라 달라진다.

## 3. 장애의 80%를 유발하는 함정과 트러블슈팅 (Critical 20% Pitfalls)

| 증상                          | 진단                                                                                                                                                               | 조치                                                                                                                                                                        |
|-------------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| PVC `Pending`                 | `describe pvc` 이벤트, 기본 StorageClass                                                                                                                           | [동적 프로비저닝](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/storage/persistent-volumes.md) 지원과 용량·접근 모드를 확인한다. |
| 확장 후 마운트 실패·동시 쓰기 | [RWO](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/storage/persistent-volumes.md)는 한 노드에서 여러 Pod가 쓸 수 있다. | 단일 작성자를 보장하거나 저장소를 분리한다.                                                                                                                                 |
| HPA `<unknown>` 지속          | `top pods` 실패 여부와 `describe hpa`                                                                                                                              | [Metrics Server](https://github.com/kubernetes-sigs/metrics-server#readme)와 각 컨테이너의 CPU 요청량을 확인한다.                                                           |

## 4. 의도적으로 배제한 80%와 확장 포인트 (Out of Scope & Next)

- 단일 노드 `hostpath` 실습은 다중 노드 장애 복구를 검증하지 않는다. 복제본마다 전용 디스크가 필요해지면 [StatefulSet의
  `volumeClaimTemplates`](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/workloads/controllers/statefulset.md)
  를 검토한다.

> Context7 · Kubernetes
> 1.32 [PV 접근 모드](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/storage/persistent-volumes.md) · [HPA 계산과 안정화](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/tasks/run-application/horizontal-pod-autoscale.md)
