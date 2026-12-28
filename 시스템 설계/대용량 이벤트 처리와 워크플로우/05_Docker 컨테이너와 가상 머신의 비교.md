# Docker 컨테이너와 가상 머신의 비교

Mac에서 실습 앱은 바로 실행되는데 MySQL과 Kafka 컨테이너를 함께 띄우면 두 서비스가 동시에 느려진다. 호스트에 여유 메모리가 보인다는 사실만으로 두 컨테이너에도 여유가 있다고 판단할 수 있을까?

## 1. Docker Desktop에서 어느 경계를 공유하는지 본다

![Mac의 Docker Desktop은 하나의 Linux VM 안에서 두 컨테이너를 실행한다. 별도 VM 두 대는 각각 독립된 게스트 커널을 부팅한다.](image/05_vm_kernel_boundary.png)

Linux 컨테이너는 격리된 환경에서 실행되는 프로세스다. 그림 왼쪽의 두 컨테이너는 파일 시스템과 프로세스 목록을 구분해 사용할 수 있지만, 시스템 호출을 처리하는 Linux 커널은 공유한다. 오른쪽에서는 각
VM이 자신의 커널을 부팅한다.

### 같은 커널에서 어떻게 서로 다른 환경이 보이는가

한 호스트 안에서 두 프로세스를 실행해도 보이는 자원과 사용할 수 있는 양을 따로 정할 수 있다. 예를 들어 서로 다른 컨테이너의 앱이 각각 `/tmp/result`에 파일을 써도 두 경로를 같은 볼륨에 연결하지
않았다면 서로 다른 파일이 생긴다. 같은 이름의 파일을 만들었다고 해서 컨테이너마다 별도의 OS를 부팅한 것은 아니다. 각 프로세스에 서로 다른 파일 시스템을 보여 주는 일을 같은 Linux 커널이 수행한다.

이번에는 MySQL 컨테이너의 프로세스만 중단됐다고 하자. Kafka는 계속 동작할 수 있으므로 이미 발행한 이벤트를 읽을 수 있다. 반면 두 컨테이너가 들어 있는 Linux VM 자체가 중단되면 양쪽 모두의 실행이
멈춘다. 장애 범위를 판단할 때 컨테이너 수와 독립된 실행 환경의 수가 달라질 수 있는 이유다.

### 자원이 부족해지는 범위

왼쪽에서 VM에 4GiB를 배정하고 MySQL이 1.5GiB, Kafka가 1.5GiB, Connect가 1.2GiB를 동시에 요구한다고 가정하자. 세 프로세스의 요구량만 4.2GiB다. 호스트 메모리가 넉넉해도
VM의 메모리 한도, 컨테이너별 제약과 실제 사용량을 함께 봐야 한다.

1. Docker Desktop의 리소스 설정에서 VM에 배정한 CPU와 메모리를 확인한다.
2. `docker stats --no-stream`으로 컨테이너별 CPU, 메모리 사용량과 한도를 같은 시점에 기록한다. 한 번의 측정으로 짧은 피크를 놓칠 수 있으므로 부하가 걸릴 때도 반복한다.
3. 세 컨테이너를 함께 실행할 때만 지연이 늘어나는지 비교한다. 호스트에서 직접 구동한 Spring Boot 프로세스는 이 컨테이너 통계에 포함되지 않는다.

> [!NOTE]
> **공식
문서** [Docker · 컨테이너와 VM](https://docs.docker.com/get-started/docker-concepts/the-basics/what-is-a-container/) · [Docker Desktop · 리소스 설정](https://docs.docker.com/desktop/settings-and-maintenance/settings/) · [Docker · 컨테이너 자원 측정](https://docs.docker.com/reference/cli/docker/container/stats/) · [Docker · 리소스 제약](https://docs.docker.com/engine/containers/resource_constraints/)

## 2. 경량 이미지를 선택하는 목적을 정한다

이미지 크기는 배포할 때 전송하고 저장할 파일의 양과 관련된다. 실행 중 사용할 메모리는 애플리케이션과 JVM 설정, 요청량에도 좌우된다. 최종 이미지에서 Gradle을 제외해 전송량을 줄여도 실행 중인 앱의 힙이
같은 비율로 줄지는 않는다.

### 같은 이미지로 두 번 실행할 때 공유되는 것

실행 이미지의 파일은 여러 읽기 전용 레이어로 저장된다. 같은 이미지로 워커 두 개를 실행하면 같은 호스트에 이미 있는 이미지 레이어를 재사용할 수 있다. 각 컨테이너에는 별도의 쓰기 레이어가 생긴다. 한쪽이 실행
중에 만든 파일은 그쪽 쓰기 레이어에 남고, 두 JVM은 각자의 메모리에서 작업을 처리한다. 따라서 이미지 한 벌을 저장한 상태에서도 실행 개수가 늘면 메모리 사용량이 달라진다.

파일이 얼마나 오래 남는지도 구분해야 한다. 같은 컨테이너를 중지했다가 다시 시작하면 기존 쓰기 레이어를 사용한다. 컨테이너를 제거하고 같은 이미지로 새로 만들면 이전 쓰기 레이어의 파일은 따라오지 않는다. 재생성
뒤에도 필요한 DB 데이터는 볼륨 같은 별도 저장소에 두고 새 인스턴스에 같은 저장소가 연결되는지 확인해야 한다.

| 바꾸려는 항목                                 | 비교할 값                                           | 함께 검증할 동작                                   |
|-----------------------------------------------|-----------------------------------------------------|----------------------------------------------------|
| JDK 기반 단일 단계에서 JRE 기반 다단계로 전환 | 동일 플랫폼에서 두 이미지의 크기                    | 실행 JAR가 시작되고 필요한 런타임 클래스를 찾는가? |
| 개발용 Mac에서 다른 CPU 환경으로 배포         | 대상 이미지의 `Architecture`와 실행 호스트의 플랫폼 | 네이티브 라이브러리를 불러올 수 있는가?            |
| 더 작은 런타임 이미지로 교체                  | 포함된 인증서와 런타임 파일                         | 실제로 필요한 TLS 연결과 파일 접근이 되는가?       |

`docker image inspect`로 이미지의 운영체제와 아키텍처를 확인한 뒤 같은 입력으로 앱을 시작해 본다. 비교 기준은 이미지 크기, 시작 성공 여부, 실행 중 자원 사용량 세 가지로 나누어 기록한다.

> [!NOTE]
> **공식
문서** [Docker · 다단계 빌드](https://docs.docker.com/build/building/multi-stage/) · [Docker · 이미지 빌드 지침](https://docs.docker.com/build/building/best-practices/) · [Docker · 이미지 정보](https://docs.docker.com/reference/cli/docker/image/inspect/) · [Docker · 이미지 레이어](https://docs.docker.com/get-started/docker-concepts/building-images/understanding-image-layers/) · [Docker · 볼륨 수명](https://docs.docker.com/engine/storage/volumes/)
