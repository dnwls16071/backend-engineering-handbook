# 타원 곡선으로 키를 합의하고 메시지에 서명하기

## 1. ECDH로 같은 비밀을 양쪽에서 계산하기

**타원 곡선 암호**(ECC)에서 개인키와 공개키의 관계는 한 방향으로 계산하기 쉽다. 정해진 기준점에 비밀 정수만큼 점 덧셈을 적용하면 공개 점을 얻는다. 이 연산을 스칼라 곱이라고 한다. 적절한 곡선과 충분히 큰 수를 쓰면 기준점과 공개 점을 모두 알아도 원래 비밀 정수를 찾아내기 어렵다. [NIST FIPS 186-5 §6 · ECDSA](https://nvlpubs.nist.gov/nistpubs/FIPS/NIST.FIPS.186-5.pdf) · [RFC 7748 §5 · 곡선 위의 스칼라 곱](https://www.rfc-editor.org/rfc/rfc7748.html#section-5)

**ECDH**는 이 성질을 이용하는 키 합의 방식이다. X25519를 예로 들면 민지는 비밀 값 `a`로 공개 값 `A`를 만들고, 준호는 `b`로 `B`를 만든다. 둘은 `A`와 `B`만 교환한다. 민지가 `X25519(a, B)`로 얻은 결과와 준호가 `X25519(b, A)`로 얻은 결과는 같은 32바이트다. [앞 문서의 RSA 키 전달](07_rsa_key_transport_and_tls_handshake.md)에서는 송신자가 파일 키를 만들어 보냈지만 여기서는 둘 다 자기 기기에서 공유 비밀을 계산한다. [RFC 7748 §6.1 · X25519 키 합의](https://www.rfc-editor.org/rfc/rfc7748.html#section-6.1)

![민지는 자기 비밀 값 a와 준호의 공개 값 B를, 준호는 자기 비밀 값 b와 민지의 공개 값 A를 X25519에 입력해 같은 공유 비밀을 얻는다.](image/09_x25519_key_agreement.png)

**ECDHE**의 마지막 E는 연결에 쓸 임시 키(ephemeral)를 뜻한다. 서버 인증서를 쓰는 TLS 1.3 최초 연결에서는 양쪽이 임시 공개 값을 교환하고, 키 파생 절차가 공유 비밀과 핸드셰이크 기록을 바탕으로 방향별 트래픽 키를 만든다. 공유 비밀이 같다는 사실만으로 상대의 이름까지 확인되지는 않는다. 클라이언트가 서버 인증서와 `CertificateVerify` 서명도 검증하는 이유다. [RFC 9846 §2 · TLS 1.3 핸드셰이크](https://www.rfc-editor.org/rfc/rfc9846.html#section-2) · [RFC 9846 §7.1 · 키 스케줄](https://www.rfc-editor.org/rfc/rfc9846.html#section-7.1) · [RFC 9846 §4.4.3 · CertificateVerify](https://www.rfc-editor.org/rfc/rfc9846.html#section-4.4.3)

ECC의 효율을 볼 때는 같은 보안 강도에서 키 크기를 비교해야 한다. NIST의 고전적 보안 강도 표에서 약 128비트 수준에 해당하는 예는 RSA 모듈러스 3072비트와 ECC P-256이다. 이 표는 키 크기 비교에 쓰이며, 서명·검증·키 합의에 걸리는 시간은 별도의 측정 대상이다. [NIST SP 800-57 Part 1 Rev. 5 표 2 · 키 길이별 보안 강도](https://nvlpubs.nist.gov/nistpubs/SpecialPublications/NIST.SP.800-57pt1r5.pdf#page=68)

## 2. ECDSA와 Ed25519로 배포 메시지 확인하기

배포자가 `release=42`라는 메시지에 서명한다고 하자. 배포자는 자기 개인키로 서명을 만들고 메시지와 서명을 함께 보낸다. 수신자는 배포자의 것으로 확인한 공개키, 받은 메시지, 서명을 검증 함수에 넣는다. 서명 뒤에 숫자 한 자리만 바뀌어도 검증에 실패한다. 메시지 내용은 그대로 읽을 수 있다. [NIST FIPS 186-5 §6 · ECDSA](https://nvlpubs.nist.gov/nistpubs/FIPS/NIST.FIPS.186-5.pdf) · [RFC 8032 §5.1 · Ed25519 키 생성·서명·검증](https://www.rfc-editor.org/rfc/rfc8032.html#section-5.1)

![같은 공개키와 서명으로 검사할 때 원문 release=42는 검증에 성공하고 한 자리가 바뀐 release=43은 실패한다.](image/09_signature_verification.png)

**ECDSA**는 메시지의 해시, 서명 개인키, 메시지별 비밀 수 `k`로 두 정수 `(r, s)`를 계산한다. 서로 다른 메시지에 같은 `k`를 재사용하면 개인키가 노출될 수 있다. 표준은 `k`를 안전한 난수로 생성하는 방식과 개인키와 메시지 해시에서 결정적으로 만드는 방식을 모두 정의한다. [NIST FIPS 186-5 §6 · ECDSA](https://nvlpubs.nist.gov/nistpubs/FIPS/NIST.FIPS.186-5.pdf)

**Ed25519**는 EdDSA의 한 종류다. RFC 8032의 Ed25519는 개인키에서 얻은 비밀 값과 메시지로 서명에 필요한 메시지별 값을 결정한다. 같은 키로 같은 메시지를 서명하면 같은 서명이 나온다. 공개키는 32바이트이고 서명은 64바이트다. 이름이 비슷한 X25519는 두 기기가 비밀을 합의할 때 쓰고, Ed25519는 메시지에 서명할 때 쓴다. [RFC 8032 §5.1 · Ed25519 키 생성·서명·검증](https://www.rfc-editor.org/rfc/rfc8032.html#section-5.1) · [RFC 7748 §6.1 · X25519 키 합의](https://www.rfc-editor.org/rfc/rfc7748.html#section-6.1)

두 역할은 한 연결 안에서도 구별할 수 있다. 예를 들어 TLS 1.3에서 `x25519`는 `key_share`에 쓸 그룹이고, `ecdsa_secp256r1_sha256`과 `ed25519`는 `CertificateVerify`에 쓸 수 있는 서명 방식이다. [핸드셰이크 흐름도](08_x509_private_ca_and_tls_handshake.md#4-tls-13-최초-핸드셰이크를-네-단계로-읽기)의 앞부분에서는 키 합의를, 서버 인증 단계에서는 서명 검증을 찾을 수 있다. [RFC 9846 §4.2.3 · 서명 알고리즘](https://www.rfc-editor.org/rfc/rfc9846.html#section-4.2.3) · [RFC 9846 §4.2.8 · Key Share](https://www.rfc-editor.org/rfc/rfc9846.html#section-4.2.8) · [RFC 9846 §4.4.3 · CertificateVerify](https://www.rfc-editor.org/rfc/rfc9846.html#section-4.4.3)
