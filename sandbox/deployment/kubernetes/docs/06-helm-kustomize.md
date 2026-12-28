# Helm과 Kustomize 80:20 핵심 정리

## 1. 본질과 핵심 메커니즘 (Core 20%)

[Jenkinsfile](../Jenkinsfile)은 빌드마다 한 도구만 사용한다. 두 방식 모두 `pod-api-blue`와 `pod-api-green` 중 대기 슬롯을 갱신한다. 활성 슬롯은 각
네임스페이스의 [공용 Service](../deploy/active.yaml)에서 `spec.selector.slot`으로 확인한다.

| 구분      | [Helm 3](https://helm.sh/docs/v3/helm/helm_upgrade/) | [Kustomize](https://kubernetes.io/docs/tasks/manage-kubernetes-objects/kustomization/) |
|-----------|------------------------------------------------------|----------------------------------------------------------------------------------------|
| 선택      | `HELM` → `boot-helm`                                 | `KUSTOMIZE` → `boot-delivery` (기본값)                                                 |
| 입력      | Chart와 이미지·슬롯 값                               | 공통 YAML과 슬롯별 overlay                                                             |
| 관리 단위 | 슬롯별 독립 릴리스와 이력                            | 슬롯별 Deployment와 Service                                                            |
| 장단점    | 패키지 재사용에 유리하나 템플릿 렌더링 필요          | YAML 차이가 명확하나 배포 이력을 따로 관리                                             |

## 2. 실무·구현의 80%를 차지하는 핵심 패턴 (Essential Patterns)

**① Helm부터 실습** — [Job 설정](07-jenkins-blue-green.md)에서 `DEPLOY_TOOL=HELM`을 선택한다. 첫 성공은 blue, 두 번째 성공은
green이다. [Chart](../deploy/helm/pod-api)는 릴리스 이름으로 리소스를 구분하고 `slot`으로 대상 Pod를 선택한다.

```sh
# EC2 에이전트에서 실행하는 핵심 명령. 변수는 Jenkins가 공급한다.
helm upgrade --install "pod-api-$NEXT_SLOT" deploy/helm/pod-api \
  --kube-context "$EKS_CLUSTER" -n boot-helm --set-string slot="$NEXT_SLOT" \
  --set-string image.repository="$ECR_REPOSITORY" --set-string image.digest="$IMAGE_DIGEST" \
  --atomic --wait --timeout 3m --history-max 5
```

**② Kustomize 비교** — 다음 빌드에서 `DEPLOY_TOOL=KUSTOMIZE`를 선택한다. `boot-delivery`에서 처음 실행하면 Helm의 현재 슬롯과 관계없이 blue로
시작한다. [blue](../deploy/kustomize/blue/kustomization.yaml)와 [green](../deploy/kustomize/green/kustomization.yaml)은
`nameSuffix`와 `slot`을 분리한다.

```sh
# 프로젝트 루트에서 이름과 selector 확인
kubectl kustomize deploy/kustomize/blue
kubectl kustomize deploy/kustomize/green
```

배포할 때는 Jenkins가 선택한 overlay에 ECR 주소와 다이제스트를 주입해 임시 디렉터리에서 `kubectl apply -k`를 실행한다.

**③ 비교** — 두 방식 모두 한 번 이상 성공한 뒤 [운영자 셸](../.aws/README.md)에서 실행한다. 선택한 네임스페이스의 슬롯만 바뀌는지 확인한다.

```sh
for ns in boot-helm boot-delivery; do
  echo "$ns"
  kubectl --context personal-kubernetes-lab -n "$ns" get svc pod-api -o jsonpath='{.spec.selector.slot}{"\n"}'
  kubectl --context personal-kubernetes-lab -n "$ns" get deploy \
    -o custom-columns='NAME:.metadata.name,IMAGE:.spec.template.spec.containers[0].image'
done
```

## 3. 장애의 80%를 유발하는 함정과 트러블슈팅 (Critical 20% Pitfalls)

- **릴리스 충돌** — 두 슬롯에 같은 Helm 릴리스 이름을 쓰면 활성 리소스가 변경될 수 있다. 릴리스 이름과 `slot`을 일치시킨다.
- **복구 범위** — Helm 3의 `--atomic`은 후보 설치·업그레이드 실패를 처리한다. 두 도구 모두 전환 후 검사 실패 시 [Jenkins](07-jenkins-blue-green.md)가
  Service를 기존 슬롯으로 복구한다. 후보 이미지와 릴리스 이력은 남는다.
- **잘못된 전환** — `deploy/active.yaml`은 최초에만 생성한다. 매번 적용하면 green이 활성일 때 blue로 돌아갈 수 있다.

## 4. 의도적으로 배제한 80%와 확장 포인트 (Out of Scope & Next)

공통 패키지를 여러 팀에 공급할 때는 Chart 버전 관리를, 환경별 라벨과 설정 차이를 검토할 때는 overlay를 우선 고려한다. 이 실습은 도구별로 리소스가 남으므로 두 방식 모두 실행하면 두 네임스페이스의
Pod가 함께 자원을 사용한다.
