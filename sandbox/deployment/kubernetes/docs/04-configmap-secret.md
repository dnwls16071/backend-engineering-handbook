# ConfigMap과 Secret 80:20 핵심 정리

## 1. 본질과 핵심 메커니즘 (Core 20%)

- **이미지와 설정 분리** — [ConfigMap](../.aws/kube_config/base/kubernetes-lab.yaml)의 `message`는 `APP_MESSAGE`
  로, [Secret](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/configuration/secret.md)
  의 `token`은 `LAB_TOKEN`으로 전달한다.
- **반영 시점** — kubelet이 컨테이너를 만들 때 [환경 변수](../.aws/kube_config/base/kubernetes-lab.yaml)를
  채운다. [ConfigMap](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/configuration/configmap.md)
  과 [Secret](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/tasks/inject-data-application/distribute-credentials-secure.md)
  을 바꿔도 기존 프로세스의 값은
  그대로다. [새 Pod로 교체](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/tutorials/configuration/updating-configuration-via-a-configmap.md)
  해야 모든 복제본에 반영된다.

![kubelet이 ConfigMap과 Secret을 Spring Boot 환경 변수로 전달한다. 환경 변수는 생성 시 고정되고 일반 볼륨 파일은 시간이 지나면 갱신된다.](../images/04-config-injection.png)

## 2. 실무·구현의 80%를 차지하는 핵심 패턴 (Essential Patterns)

**① 값 노출 없이 주입 확인** — [공통 준비](../README.md)에서 만든 Secret이 없을 때만
난수를 [표준 입력으로 전달](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_create/kubectl_create_secret_generic/)
한다. [컨트롤러](../src/main/kotlin/io/github/dnwls16071/kubernetes/pod/PodInfoController.kt)는 공백이 아닌 문자가 있는지만 반환한다.

```sh
if existing=$(kubectl --context=docker-desktop -n boot-lab get secret \
  kubernetes-lab-secret --ignore-not-found -o name) && [ -z "$existing" ]; then
  openssl rand -hex 24 | kubectl --context=docker-desktop -n boot-lab \
    create secret generic kubernetes-lab-secret --from-file=token=/dev/stdin
fi
kubectl --context=docker-desktop -n boot-lab apply -k .aws/kube_config/overlays/local
kubectl --context=docker-desktop -n boot-lab rollout status deployment/kubernetes-lab
svc=/api/v1/namespaces/boot-lab/services/http:kubernetes-lab:http/proxy/pod
kubectl --context=docker-desktop get --raw "$svc"
# message = Hello from Kubernetes, secretConfigured = true
```

**② 변경 전후 대조** — 같은 터미널에서 `name`과 `message`를 함께 비교한다.

```sh
kubectl --context=docker-desktop -n boot-lab patch configmap kubernetes-lab-config \
  --type=merge -p '{"data":{"message":"Updated"}}'
kubectl --context=docker-desktop get --raw "$svc"  # 기존 Pod, Hello from Kubernetes
kubectl --context=docker-desktop -n boot-lab rollout restart deployment/kubernetes-lab
kubectl --context=docker-desktop -n boot-lab rollout status deployment/kubernetes-lab
kubectl --context=docker-desktop get --raw "$svc"  # 새 Pod, Updated
```

## 3. 장애의 80%를 유발하는 함정과 트러블슈팅 (Critical 20% Pitfalls)

| 증상                                  | 진단                                                                                       | 조치                                                                                                                                                                           |
|---------------------------------------|--------------------------------------------------------------------------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `CreateContainerConfigError`          | `describe pod`의 누락된 이름·키                                                            | 같은 네임스페이스의 [필수 키](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/configuration/secret.md) `token`, `message`를 복구한다. |
| `secretConfigured=true`인데 인증 실패 | `isNotBlank()`는 만료·권한을 검사하지 않는다.                                              | 원문 출력 없이 만료와 권한을 확인하고 교체 후 재배포한다.                                                                                                                      |
| Secret이 Git에 노출됨                 | [Base64는 복원 가능](https://kubernetes.io/docs/concepts/security/secrets-good-practices/) | 즉시 폐기·재발급하고 조회 권한을 제한한다.                                                                                                                                     |

## 4. 의도적으로 배제한 80%와 확장 포인트 (Out of Scope & Next)

- 재배포 없이 변경해야 할
  때 [볼륨 마운트](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/configuration/configmap.md)
  와 앱의 파일 재로딩을 함께 도입한다. `subPath` 마운트에는 갱신이 전파되지 않는다.

> Context7 · Kubernetes
> 1.32 [ConfigMap 갱신](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/tutorials/configuration/updating-configuration-via-a-configmap.md) · [Secret 주입 조건](https://github.com/kubernetes/website/blob/snapshot-final-v1.32/content/en/docs/concepts/configuration/secret.md)
