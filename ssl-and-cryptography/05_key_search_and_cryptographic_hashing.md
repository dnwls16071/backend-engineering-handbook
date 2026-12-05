# 키 전수 탐색과 데이터의 디지털 지문

## 1. 무차별 대입과 양자 탐색에서 세는 것

키가 3비트라면 후보는 `000`부터 `111`까지 8개다. 한 비트 늘리면 각 후보 뒤에 `0` 또는 `1`이 붙어 16개가 된다. 균등하게 뽑은 비밀 키가 하나이고 정답을 판별할 수 있다면, 서로 다른 후보를 차례로 확인할 때 평균적으로 전체의 절반가량을 살펴본다. AES-128의 키 공간은 같은 원리로 2¹²⁸개다. [NIST · AES 표준 발표와 DES 키 길이](https://www.nist.gov/news-events/news/2001/12/commerce-secretary-announces-new-standard-global-information-security)

그로버(Grover) 알고리즘은 N개 후보 중 하나를 찾는 데 필요한 이상적인 양자 조회 횟수를 √N 규모로 줄인다. AES-128이라면 이론상 약 2⁶⁴ 규모의 조회다. 실제 소요 시간을 구하려면 조회 한 번을 수행하는 양자 회로의 비용과 순서대로 실행해야 하는 단계까지 계산해야 한다. [NIST · 양자 컴퓨터와 AES 키 길이](https://csrc.nist.gov/Projects/post-quantum-cryptography/faqs)

## 2. 짧은 메시지도 일회용 패드로 숨길 수 있는 이유

암호문이 `10`이고 평문과 패드가 각각 2비트라고 하자. 평문이 `00`이었다면 패드는 `10`, 평문이 `11`이었다면 패드는 `01`이다. 네 평문 후보 각각에 대해 암호문 `10`을 만드는 패드가 정확히 하나씩 있다. [MIT 6.857 · 일회용 패드와 완전 비밀성](https://web.mit.edu/6.857/OldStuff/Fall03/handouts/L04-unconditional.pdf#page=4)

![평문 00, 01, 10, 11에 각각 패드 10, 11, 00, 01을 XOR하면 네 경우 모두 암호문 10이 된다.](image/05_one_time_pad_candidates.png)

평문과 길이가 같은 비밀 패드를 평문과 독립적으로 균등하게 뽑아 한 번만 쓰면, 암호문을 본 뒤에도 각 평문 후보의 확률은 관찰 전과 같다. 예를 들어 `00`이 원래 더 흔했다면 관찰 후에도 그만큼 더 흔하다. 이것이 **완전 비밀성**이다. 이 예에서는 2비트 평문을 보낼 때마다 새 비밀 패드 2비트를 공유해야 한다. [MIT 6.857 · 일회용 패드와 완전 비밀성](https://web.mit.edu/6.857/OldStuff/Fall03/handouts/L04-unconditional.pdf#page=4)

## 3. DES에서 AES로 넘어갈 때 공개 검토가 한 일

DES의 유효 키 길이는 56비트다. 전용 하드웨어로 그 키 공간을 훑는 일이 현실화되면서 더 긴 키를 지원하는 표준이 필요해졌다. 가장 짧은 AES 키도 128비트이므로 후보 수는 DES의 2⁷²배다. [NIST · AES 표준 발표와 DES 키 길이](https://www.nist.gov/news-events/news/2001/12/commerce-secretary-announces-new-standard-global-information-security)

NIST는 1998년에 후보 15개를 공개했다. 연구자들의 분석과 의견을 받아 최종 후보 5개를 추린 뒤, 추가 공개 검토를 거쳐 2000년에 Rijndael을 선정했다. 2001년에는 FIPS 197로 발표했다. 이 과정을 통해 외부 연구자도 설계와 구현을 검토하고 선정 근거를 확인할 수 있었다. AES 내부 연산은 [앞 문서의 라운드 그림](04_symmetric_encryption_and_block_cipher_modes.md#4-aes로-16바이트-블록-변환하기)에서 볼 수 있다. [NIST · AES 공개 선정 기록](https://csrc.nist.gov/Projects/Cryptographic-Standards-and-Guidelines/Archived-Crypto-Projects/AES-Development)

## 4. 파일의 디지털 지문을 이해하는 네 가지 질문

배포 파일을 받은 사람이 SHA-256을 계산해 신뢰하는 배포 경로의 기대값과 비교한다고 하자. **같은 파일이면 같은 값이 나오는가?** 같은 바이트열에는 항상 같은 256비트 다이제스트가 나온다. 파일과 기대값을 모두 바꿀 수 있는 상황에서는 이 비교만으로 배포자를 확인할 수 없다. [파일 해시와 HMAC 비교](01_understanding_checksums_and_cryptographic_hashes.md#2-해시-다이제스트와-인증의-차이) [NIST FIPS 180-4 · SHA-256](https://nvlpubs.nist.gov/nistpubs/FIPS/NIST.FIPS.180-4.pdf) · [Fedora · 서명된 체크섬 검증](https://fedoraproject.org/security/)

- **다이제스트 하나가 주어졌을 때**, 그 값이 나오는 입력 하나를 찾기 어려운가? 이것이 역상 저항성이다. [NIST · 암호학적 해시 함수 정의](https://csrc.nist.gov/glossary/term/cryptographic_hash_function)
- **원본 파일 하나가 주어졌을 때**, 같은 다이제스트를 내는 다른 파일을 찾기 어려운가? 이것이 제2역상 저항성이다. [NIST · 해시 함수의 보안 강도](https://csrc.nist.gov/projects/hash-functions)
- **두 파일을 모두 자유롭게 고를 때**, 같은 다이제스트를 내는 서로 다른 쌍을 찾기 어려운가? 이것이 충돌 저항성이다. [NIST · 암호학적 해시 함수 정의](https://csrc.nist.gov/glossary/term/cryptographic_hash_function)

## 5. SHA-256의 비트 연산을 abc로 따라가기

줄바꿈 없는 `abc`는 `61 62 63` 세 바이트다. 패딩은 바로 뒤에 비트 `1`을 붙이고 `0`으로 채운 뒤, 마지막 64비트에 원래 메시지의 비트 길이를 적는다. 이 예에서는 한 블록이 64바이트가 되고, 첫 32비트 워드는 `61626380`, 마지막 워드는 `00000018`이다. 16진수 `18`은 십진수 24다. [NIST · SHA-256 계산 예제](https://csrc.nist.gov/CSRC/media/Projects/Cryptographic-Standards-and-Guidelines/documents/examples/SHA256.pdf)

![abc에 패딩을 붙여 512비트 블록을 만들고, 16개 워드를 64개로 확장한다. 64라운드를 거쳐 이전 상태와 합산하면 256비트 다이제스트가 나온다.](image/05_sha256_block_processing.png)

블록을 32비트 워드 16개로 읽은 뒤, 회전·시프트·XOR·덧셈으로 총 64개의 워드를 준비한다. 각 라운드는 워드 하나와 라운드 상수 하나를 사용해 작업 변수 8개를 갱신한다. 예를 들어 선택 함수 `Ch(e,f,g) = (e AND f) XOR ((NOT e) AND g)`는 각 비트 자리에서 `e`가 1이면 `f`의 비트를, 0이면 `g`의 비트를 고른다. 덧셈에서는 하위 32비트만 남긴다. [NIST FIPS 180-4 · SHA-256](https://nvlpubs.nist.gov/nistpubs/FIPS/NIST.FIPS.180-4.pdf)

직접 계산한 값을 확인할 때는 중간값도 비교할 수 있다. `abc`의 첫 라운드 직후 변수 `a`는 `5d6aebcd`다. 64라운드가 끝나면 작업 변수를 블록 처리 전의 상태에 각각 더한다. 이 예에서는 마지막 블록이므로 결과 워드 8개를 순서대로 이어 붙인 값이 최종 다이제스트 `ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad`다. [NIST · SHA-256 계산 예제](https://csrc.nist.gov/CSRC/media/Projects/Cryptographic-Standards-and-Guidelines/documents/examples/SHA256.pdf)

## 6. 해시 충돌, 비트코인 채굴, 레인보우 테이블 구분하기

**비둘기집 원리**를 2비트 해시에 적용하면 가능한 출력은 네 개뿐이다. 서로 다른 입력 다섯 개를 넣으면 적어도 둘은 출력이 같다. 실제 SHA-256에도 충돌은 존재한다. NIST가 제시하는 일반적인 고전 모델에서 SHA-256의 충돌 저항 강도는 128비트, 주어진 해시값의 역상 저항 강도는 256비트다. [NIST · 해시 함수의 보안 강도](https://csrc.nist.gov/projects/hash-functions)

![서로 다른 다섯 입력을 네 해시값에 배치한 예에서 B와 E는 같은 값 01에 들어간다.](image/05_hash_pigeonhole_principle.png)

**비트코인 채굴**에서 찾는 것은 목표값 이하의 해시를 내는 블록 헤더 하나다. 채굴자는 논스 등 헤더의 입력을 바꾸고, 검증자는 제시된 80바이트 헤더의 해시가 목표 범위에 드는지 확인한다. 서로 다른 두 헤더의 해시가 같아야 한다는 조건은 없다. [Bitcoin 개발자 문서 · 블록 헤더](https://developer.bitcoin.org/reference/block_chain.html#block-headers)

**레인보우 테이블**은 미리 계산한 결과를 재활용해 저장된 해시에 대응하는 비밀번호 후보를 찾는 기법이다. 비밀번호마다 고유한 솔트를 주면 같은 비밀번호라도 해시 계산의 입력이 달라져 공통 사전 계산표를 재사용하기 어렵다. 비밀번호 저장에는 후보 하나를 계산하는 비용도 높일 수 있는 Argon2id 같은 전용 함수를 사용한다. [OWASP · 비밀번호 저장과 솔트](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html)
