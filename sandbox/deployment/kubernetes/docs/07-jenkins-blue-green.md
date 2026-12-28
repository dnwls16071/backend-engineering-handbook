# Jenkins 인프라 자동화와 Blue/Green 배포 80:20 핵심 정리

## 1. 본질과 핵심 메커니즘 (Core 20%)

![Jenkins가 변경을 감지한 뒤 인프라 계획과 앱 배포를 구분하고 검증된 후보로 Service를 전환하는 흐름](../images/07-jenkins-blue-green.png)

- [컨트롤러](../.jenkins/agent.groovy)는 실행 슬롯을 0으로
  두고 [두 에이전트](https://www.jenkins.io/doc/book/security/controller-isolation/)에 실행을 맡긴다. 같은 VPC에서 각 EC2가 전용 IAM 역할과
  WebSocket을 사용한다.
- [kubernetes-infra](../Jenkinsfile.infra)가 [5분마다 main을 확인](https://www.jenkins.io/doc/book/pipeline/syntax/#triggers)
  한다. 인프라 변경은 계획까지만 실행한다. 수동 `APPLY`와 `DESTROY`는 [저장된 계획](https://developer.hashicorp.com/terraform/cli/commands/plan)
  을 [승인](https://www.jenkins.io/doc/pipeline/steps/pipeline-input-step/)받은 뒤 실행한다.
- `APPLY`는 삭제·교체가 포함되면 중단한다. EKS 노드, 애드온과 [RBAC](../.aws/kube_config/bootstrap.yaml) 준비 후 S3의 `dev/ready`에 인프라 관련 Git
  경로의 해시를 기록하고 [배포 Job을 호출](https://www.jenkins.io/doc/pipeline/steps/pipeline-build-step/)
  한다. [공유 잠금](https://plugins.jenkins.io/lockable-resources/)은 호출 전에 해제한다.
- [kubernetes-deploy](../Jenkinsfile)는 대상 커밋을 확인하고 [선택한 도구](06-helm-kustomize.md)로 대기 슬롯을 갱신한다. 다이제스트와 `GET /pod` 응답을
  검증한 뒤 [Service](../deploy/active.yaml)의 `selector.slot`을 전환한다.

## 2. 실무·구현의 80%를 차지하는 핵심 패턴 (Essential Patterns)

**① 최초 등록** — [AWS 구성 1~3절](../.aws/README.md) 이후 `Manage Jenkins → Nodes`에서 `infra`, `deploy`가 온라인인지 확인한다.
신뢰한 `main`의 변경을 푸시한 뒤 Jenkins
루트에 [Pipeline script from SCM](https://www.jenkins.io/doc/book/pipeline/getting-started/#defining-a-pipeline-in-scm) Job
두 개를 아래 순서로 만든다.
두 Job 모두 Git 저장소 루트 HTTPS URL과 `*/main`을 지정한다. 비공개 저장소라면 읽기 전용 자격 증명을 등록한다.

| Job 이름            | Script Path                                       | 최초 설정                                                       |
|---------------------|---------------------------------------------------|-----------------------------------------------------------------|
| `kubernetes-deploy` | `sandbox/deployment/kubernetes/Jenkinsfile`       | 아래 세 파라미터 등록 후 저장. 직접 실행은 EKS 준비 후 진행     |
| `kubernetes-infra`  | `sandbox/deployment/kubernetes/Jenkinsfile.infra` | `Build Now`로 첫 `PLAN` 실행. 이후 `Build with Parameters` 사용 |

배포 Job의 `This project is parameterized`에서 Choice `DEPLOY_TOOL`(첫 줄 `KUSTOMIZE`, 다음 줄 `HELM`), Boolean `TEST_ROLLBACK`
(해제), String `EXPECTED_COMMIT`(빈 값)을 설정한다.
인프라 Job에서 `ACTION=APPLY`, `DEPLOY_TOOL=HELM`으로 시작한다. 계획을 확인한 후 15분 안에 `admin` 또는 Jenkins 관리자가 승인한다. 성공 시 같은 커밋으로
`boot-helm`에 첫 배포가 진행된다.

**② 전환 검증** — `kubernetes-deploy`에서 같은 도구로 한 번 더 실행해 blue → green을 확인한다. 선택한 도구의 네임스페이스에서 Service의 슬롯, 응답 `message`와 Pod
이름을
대조한다. [HTTP 요청](../http/pod.http)도 이 네임스페이스에 맞춘다.

```sh
ns=boot-helm  # KUSTOMIZE는 boot-delivery
kubectl --context personal-kubernetes-lab -n "$ns" get svc pod-api -o jsonpath='{.spec.selector.slot}{"\n"}'
kubectl --context personal-kubernetes-lab get --raw "/api/v1/namespaces/$ns/services/http:pod-api:http/proxy/pod"
kubectl --context personal-kubernetes-lab -n "$ns" get deploy,pods -L slot
```

**③ 복구 연습** — 같은 도구에서 `TEST_ROLLBACK=true`로 실행한다. 후보 전환과 응답 확인 후 의도적으로 실패한다. 빌드 결과는 `FAILURE`이며 위 명령으로 원래 슬롯과 응답의 복귀를
확인한다. 다음에는 `KUSTOMIZE`로 바꿔 `boot-delivery`에서 동일하게 반복한다.

**자동 배포** — 앱만 변경하면 `kubernetes-infra`의 `SCM → DEPLOY`와 하위 Job의 `KUSTOMIZE`, `TEST_ROLLBACK=false`를
확인한다. [경로별 규칙](../README.md#main에-푸시하면)에 따라 문서만 바뀌면 `SKIP`이다. 수동 배포는 인프라 변경 감지를 거치지 않으므로 적용 완료 후에만 사용한다.

## 3. 장애의 80%를 유발하는 함정과 트러블슈팅 (Critical 20% Pitfalls)

| 증상                    | 확인·조치                                                                                                                                                                      |
|-------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 노드 오프라인           | SSM에서 컨트롤러의 `sudo cloud-init status --long`과 `sudo docker logs --tail 50 jenkins` 확인. 에이전트 EC2의 시스템 로그, 등록 키 조회 권한과 내부 8080 경로 확인            |
| `dev/ready` 누락·불일치 | EKS 삭제 또는 적용 중단 여부 확인. 인프라 계획 재검토 후 `APPLY` 실행. `PLAN`만으로 배포가 열리지 않음. 해시는 AWS의 실제 변경 여부까지 검사하지 않음                          |
| `Forbidden`             | [Access Entry](../.terraform-config/kubernetes-module/main.tf)와 [RoleBinding](../.aws/kube_config/bootstrap.yaml)에서 `kubernetes-lab:delivery` 그룹과 대상 네임스페이스 확인 |
| 전환 후 실패            | 이전 슬롯으로 복구하고 응답 재검사. [JSON Patch](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_patch/)의 `test` 실패 시 다른 작업이 Service를 변경했는지 확인 |

## 4. 의도적으로 배제한 80%와 확장 포인트 (Out of Scope & Next)

- 첫 배포에는 복구할 슬롯이 없다. 에이전트 중단이나 API 장애가 발생하면 Service와 실제 응답을 직접 대조한다.
- `infra`는 클러스터 관리자다. [노드 라벨만으로 Job 권한을 제한할 수 없다](https://www.jenkins.io/doc/book/security/build-authorization/). 관리자만
  Job을 변경·재실행할 수 있게 하고 외부 PR을 실행하지 않는다. 다중 사용자 환경에서는 별도 빌드 권한과 일회성 에이전트를 적용한다.
