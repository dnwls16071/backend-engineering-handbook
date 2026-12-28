# Jenkins와 Kubernetes Blue/Green 배포 80:20 핵심 정리

## 1. 본질과 핵심 메커니즘 (Core 20%)

[**Jenkinsfile**](../Jenkinsfile)은 한 번 빌드한 이미지를 Helm으로 검증한 뒤 Kustomize로 대기 색상에 배포한다. 아래는 Blue가 서비스 중인 예다. 다음 배포에서는 두 색상의
역할이 바뀐다.

![Git 변경 감지부터 Jenkins 빌드, Helm 검증, Kustomize Green 배포, Service 전환 및 실패 시 Blue 복구까지의 전체 흐름](../images/07-jenkins-blue-green.png)

- **배포와 전환 분리** — `pod-api-blue`와 `pod-api-green`은 각 색상에 고정된 검증용 Service다. 사용자 요청용 [
  `pod-api`](../deploy/kustomize/active.yaml)는 `app=pod-api`와 `slot`이 모두 일치하는
  Pod를 [선택한다](https://kubernetes.io/docs/concepts/services-networking/service/).
- **전환 조건** — 새
  Deployment의 [롤아웃](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_rollout/kubectl_rollout_status/)과 색상별
  `GET /pod`를 확인한다. 기존 색상이 그대로일 때만 [JSON Patch](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_patch/)의
  `test`와 `replace`로 고정 Service를 전환한다.
- **복구 조건** — 전환 후 고정 Service에서 예상 색상이 확인되지 않으면 직전 색상으로 되돌려 재검사한다. 복구가 성공해도 실패한 빌드는 실패로 남긴다.

## 2. 실무·구현의 80%를 차지하는 핵심 패턴 (Essential Patterns)

**① 컨트롤러 실행** — [6단계](06-helm-kustomize.md)를 먼저 완료하고 프로젝트 루트에서 실행한다. [Compose](../ci/jenkins/compose.yaml)는 컨트롤러만
띄운다. [Dockerfile](../ci/jenkins/Dockerfile)과 [플러그인 목록](../ci/jenkins/plugins.txt)을 함께 관리한다.

```sh
docker --context desktop-linux compose -f ci/jenkins/compose.yaml up -d --build
```

[로컬 Jenkins](http://127.0.0.1:18082)에서 [최초 설정](https://www.jenkins.io/doc/book/installing/docker/)을 마친다. 초기 암호는 로컬에서만
확인한다. 추가 플러그인은 선택하지 않아도 된다.

```sh
docker --context desktop-linux compose -f ci/jenkins/compose.yaml exec jenkins \
  cat /var/jenkins_home/secrets/initialAdminPassword
```

**② Mac 에이전트 연결** — [노드 관리](https://www.jenkins.io/doc/book/using/using-agents/)에서 Built-In Node의 실행 슬롯을 0으로 설정한다.
Permanent Agent를 만들고 이름과 레이블을 `desktop`, 실행 슬롯을 1, 원격 루트를 Mac의 `$HOME/.kubernetes-lab-agent`에 해당하는 **절대 경로**로 지정한다. 연결
방식은 *Launch agents by connecting it to the controller*를 선택한다.

Mac에는 JDK 25, Git, Docker Desktop, kubectl, Helm 3, jq가 필요하다. 아래 명령은 Bash에서 실행한다. 노드 화면의 에이전트 시크릿을 입력하고 터미널을 유지한다.

```bash
umask 077
agent="$HOME/.kubernetes-lab-agent"
mkdir -p "$agent"
export JAVA_HOME=$(/usr/libexec/java_home -v 25)
export PATH="$PWD/ci/jenkins/bin:$JAVA_HOME/bin:$PATH"
export KUBECONFIG="$agent/kubeconfig"
kubectl --kubeconfig "$HOME/.kube/config" --context docker-desktop config view \
  --minify --flatten --raw > "$KUBECONFIG"
curl -fsS http://127.0.0.1:18082/jnlpJars/agent.jar -o "$agent/agent.jar"
read -rs -p 'Agent secret: ' secret
printf '%s' "$secret" > "$agent/secret"
unset secret
java -jar "$agent/agent.jar" -url http://127.0.0.1:18082/ -name desktop \
  -secret "@$agent/secret" -webSocket -workDir "$agent"
```

이 에이전트는 Mac 사용자 권한으로 빌드한다. 신뢰하는 저장소와 브랜치만 연결하고 외부 PR을 자동 실행하지 않는다. Docker 소켓과 kubeconfig를 컨트롤러에 마운트하지 않는다.

**③ 자동
배포** — [Pipeline script from SCM](https://www.jenkins.io/doc/book/pipeline/getting-started/#defining-a-pipeline-in-scm)
으로 Pipeline Job 하나를 만든다. Git 저장소는 이 저장소의 루트, 브랜치는 `*/main`, Script Path는 `sandbox/deployment/kubernetes/Jenkinsfile`이다.
비공개 저장소는 Jenkins Credentials에서 읽기 전용 자격 증명을 선택한다.

원격 브랜치에 Jenkinsfile이 반영되면 첫 빌드를 수동 실행한다. 이후 [
`pollSCM('H/5 * * * *')`](https://www.jenkins.io/doc/book/pipeline/syntax/#triggers)으로 5분마다 변경을 검사한다. 이 저장소의 다른 문서 변경도
감지하므로 필요하면 Git 플러그인의 Included Regions에 `sandbox/deployment/kubernetes/.*`를 지정한다.

| 단계                         | 통과 조건                                                           |
|------------------------------|---------------------------------------------------------------------|
| Test & package → Build image | 테스트와 bootJar 성공 후 `ci-빌드번호-시각` 태그로 로컬 이미지 생성 |
| Helm · verify                | `boot-helm` 릴리스 적용 후 `message=helm`                           |
| Kustomize · preview          | 현재 색상 응답 정상, 대기 색상 롤아웃 완료 및 해당 색상 응답 확인   |
| Switch & verify              | 고정 Service로 새 색상 확인. 첫 배포는 Blue로 시작                  |

## 3. 장애의 80%를 유발하는 함정과 트러블슈팅 (Critical 20% Pitfalls)

**롤백 훈련** — 정상 배포 후 *Build with Parameters*에서 `TEST_ROLLBACK=true`로 실행한다. 전환 직후 의도적으로 실패시킨다. 실행 전후 고정 Service의 색상과 응답을
비교한다.

```sh
kubectl --context docker-desktop -n boot-delivery get pods -L slot
kubectl --context docker-desktop -n boot-delivery get endpointslices \
  -l kubernetes.io/service-name=pod-api
kubectl --context docker-desktop get --raw /api/v1/namespaces/boot-delivery/services/http:pod-api:http/proxy/pod
```

- **후보 검증 실패** — 고정 Service는 변경하지 않는다. `kubectl --context docker-desktop -n boot-delivery describe pod <Pod명>`으로 이미지와
  readiness 이벤트를 확인한다.
- **전환 직후 이전 응답** — 선택자 반영을 기다리며 2초 간격으로 최대 15회
  검사한다. [포트 포워딩](https://kubernetes.io/docs/reference/kubectl/generated/kubectl_port-forward/)은 선택한 Pod에 연결되므로 기존 세션을 전환
  판정에 쓰지 않는다.
- **복구 실패** — 컨트롤러 중단이나 외부 변경까지 자동 복구를 보장하지 않는다. 양쪽 검증용 Service를 확인한 뒤 정상 색상으로만 전환한다. 복구 범위는 고정 Service이며 Helm 리비전이나
  데이터는 유지한다.

### Docker Desktop 검증 기록

2026-12-28에 Jenkins 2.580.2와 Mac 에이전트에서 작업 파일의 복사본으로 실행했다. 원격 Git 변경 감지는 검증에서 제외했다. 아래 빌드 번호는 임시 검증 Job 기준이다.

| 빌드 | Helm 응답 | 고정 Service의 응답 변화        | Jenkins 결과           |
|------|-----------|---------------------------------|------------------------|
| #7   | `helm`    | Green → Blue                    | 성공                   |
| #8   | `helm`    | Blue → Green → 실패 주입 → Blue | 의도한 실패, 복구 확인 |
| #9   | `helm`    | Blue → Green                    | 성공                   |

마지막 빌드에서 테스트 2개가 통과했다. Helm과 Green이 같은 이미지 태그를 사용했고, 클러스터 내부의 임시 Pod에서 `http://pod-api/pod`와 `http://pod-api-green/pod`를
호출했을 때 같은 Pod 이름을 받았다. Blue도 별도 Service로 응답했다.

## 4. 의도적으로 배제한 80%와 확장 포인트 (Out of Scope & Next)

Docker Desktop 단일 노드에서 검증했다. 여러 노드에 배포할 때는 레지스트리와 이미지 다이제스트, 전용 배포 권한을 준비한다. 데이터베이스 변경이 있다면 두 버전 모두 읽고 쓸 수 있는 스키마가 필요하다.

실습 종료 시 에이전트 터미널에서 Ctrl+C를 누르고 아래 명령으로 컨트롤러를 중지한다. 앱은 계속 실행된다.

```sh
docker --context desktop-linux compose -f ci/jenkins/compose.yaml down
```
