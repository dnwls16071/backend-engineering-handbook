# Jenkins와 Blue/Green 배포 80:20 핵심 정리

## 1. 본질과 핵심 메커니즘 (Core 20%)

![같은 VPC에서 Jenkins EC2가 ECR에 이미지를 올리고 선택한 도구와 네임스페이스에만 배포한다. 후보 검증 후 Service 대상을 바꾸고 실패하면 이전 슬롯으로 복구한다.](../images/07-jenkins-blue-green.png)

- [EC2 초기화](../.terraform-config/kubernetes-module/bootstrap.tftpl)가 컨트롤러와 `aws` 에이전트를
  구성한다. [초기화 훅](https://www.jenkins.io/doc/book/managing/groovy-hook-scripts/)으로 컨트롤러 실행 슬롯을 0개로 설정한다. 에이전트는 호스트에서
  WebSocket으로 연결하고 인스턴스 역할로 ECR과 EKS에 접근한다.
- [Jenkinsfile](../Jenkinsfile)은 [선택한 도구](06-helm-kustomize.md)의 네임스페이스에서 활성 슬롯을 확인하고 반대 슬롯에 배포한다. 슬롯 전용 Service에서 응답을
  확인한 뒤 [공용 Service](../deploy/active.yaml)의 `selector.slot`을 바꾼다. 최초 배포는 `blue`다.

## 2. 실무·구현의 80%를 차지하는 핵심 패턴 (Essential Patterns)

**① 첫 실행** — [AWS 구성 1~3절](../.aws/README.md)을 진행한다. SSM 터널에서 Jenkins의 `Manage Jenkins → Nodes`에 `aws`가 온라인인지 확인한다. 변경한
파일이 원격 `main`에 있는
상태에서 [Pipeline script from SCM](https://www.jenkins.io/doc/book/pipeline/getting-started/#defining-a-pipeline-in-scm)
Job 하나를 만든다.

| 항목                                                                            | 설정                                                                                     |
|---------------------------------------------------------------------------------|------------------------------------------------------------------------------------------|
| SCM                                                                             | Git · 저장소 루트의 HTTPS URL. 비공개라면 Jenkins Credentials에 읽기 전용 자격 증명 등록 |
| Branch Specifier                                                                | `*/main`                                                                                 |
| Script Path                                                                     | `sandbox/deployment/kubernetes/Jenkinsfile`                                              |
| [Choice Parameter](https://www.jenkins.io/doc/book/pipeline/syntax/#parameters) | `DEPLOY_TOOL` · `KUSTOMIZE` (기본값), `HELM`                                             |
| Boolean Parameter                                                               | `TEST_ROLLBACK` · 기본값 `false`                                                         |

처음부터 Helm으로 실습하려면 Job 생성 시 `This project is parameterized`에서 위 항목을 미리 등록한다. `Build with Parameters`에서 `HELM`을 선택한다. 파라미터
없이 첫 실행을 시작하면 `KUSTOMIZE`를 사용한다. 이후에는 Jenkinsfile이 파라미터를 정의한다.

**② 전환 검증** — 같은 도구로 두 번 실행해 blue → green을 확인한다. 선택한 도구의 네임스페이스에서 Service의 슬롯, 응답 `message`와 Pod 이름을
대조한다. [HTTP 요청](../http/pod.http)도 이 네임스페이스에 맞춘다.

```sh
ns=boot-helm  # KUSTOMIZE는 boot-delivery
kubectl --context personal-kubernetes-lab -n "$ns" get svc pod-api -o jsonpath='{.spec.selector.slot}{"\n"}'
kubectl --context personal-kubernetes-lab get --raw "/api/v1/namespaces/$ns/services/http:pod-api:http/proxy/pod"
kubectl --context personal-kubernetes-lab -n "$ns" get deploy,pods -L slot
```

**③ 복구 연습** — 같은 도구에서 `TEST_ROLLBACK=true`로 실행한다. 후보 전환과 응답 확인 후 의도적으로 실패한다. 빌드 결과는 `FAILURE`이며 위 명령으로 원래 슬롯과 응답의 복귀를
확인한다. 다음에는 `KUSTOMIZE`로 바꿔 `boot-delivery`에서 동일하게 반복한다.

**자동 배포** — [pollSCM](https://www.jenkins.io/doc/book/pipeline/syntax/#triggers)이 5분 간격으로 저장소의 `main` 변경을 확인한다. 자동 실행은
`KUSTOMIZE`와 `TEST_ROLLBACK=false`를 사용한다. 빌드 원인이 SCM 변경인지, Helm 단계가 건너뛰어졌는지 확인한다.

## 3. 장애의 80%를 유발하는 함정과 트러블슈팅 (Critical 20% Pitfalls)

| 증상                                   | 확인·조치                                                                                                                                                                                                          |
|----------------------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 에이전트 대기                          | SSM 세션에서 `sudo cloud-init status --long`, `sudo journalctl -u jenkins-agent -n 50`과 노드 라벨 `aws` 확인                                                                                                      |
| `Forbidden`                            | [EC2 역할과 Access Entry](../.terraform-config/kubernetes-module/main.tf), [RoleBinding](../.aws/kube_config/bootstrap.yaml)의 그룹과 네임스페이스 대조                                                            |
| 기존 `boot-helm/pod-api`에 `slot` 없음 | 이전 실습용 `pod-api` 릴리스가 있는지 확인한다. 기존 사용처를 점검하고 별도로 정리한 뒤 재시도한다. Jenkins는 기존 Service를 덮어쓰지 않는다.                                                                      |
| 전환 실패                              | 후보 응답 실패 시 기존 경로 유지. 전환 뒤 검사 실패 시 이전 슬롯 복구 시도. [JSON Patch](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_patch/)의 `test`가 실패하면 다른 변경이 있었는지 먼저 확인 |

## 4. 의도적으로 배제한 80%와 확장 포인트 (Out of Scope & Next)

- 첫 배포에는 복구할 슬롯이 없다. 에이전트 중단이나 API 장애가 발생하면 Service와 실제 응답을 직접 대조한다.
- [컨트롤러와 빌드의 격리](https://www.jenkins.io/doc/book/security/controller-isolation/)는 이 실습에서 제한적이다. Docker 권한을 가진 에이전트와
  컨트롤러가 한 EC2를 공유하므로 신뢰한 브랜치만 빌드한다. 외부 PR을 실행할 때는 별도 일회성 에이전트와 배포 권한 분리가 필요하다.
