# RSA 키 전달과 TLS 핸드셰이크

## 1. 서로 비밀 키를 공유하지 않은 두 사람이 파일 키를 전달하기

민지가 준호에게 보고서를 보낸다고 하자. 민지는 먼저 준호의 것으로 확인한 공개키를 준비한다. [앞 문서](06_message_authentication_key_derivation_and_file_encryption.md)에서는 두 사람이 공유한 암호 문구로 파일 키를 보호했다. 여기서는 민지가 무작위 파일 키를 만들고 **RSA-OAEP**로 그 키를 암호화한다. 준호는 자신의 RSA 개인키로 파일 키를 복원한다. 보고서 본문은 파일 키를 사용하는 AES-GCM으로 보호할 수 있다. [RFC 7516 §3.3 · RSA-OAEP와 AES-GCM 조합](https://www.rfc-editor.org/rfc/rfc7516.html#section-3.3) · [RFC 8017 §7.1 · RSAES-OAEP](https://www.rfc-editor.org/rfc/rfc8017.html#section-7.1)

공개키 파일을 읽을 수 있다는 사실만으로 그 키가 준호의 것인지 판단할 수는 없다. 웹에서는 인증서의 신뢰 경로와 접속할 서비스 이름을 확인한다. 공개키는 누구나 사용할 수 있으므로, 준호가 RSA-OAEP 복호화에 성공했다는 사실만으로 송신자를 민지라고 식별할 수도 없다. [RFC 9525 §6 · 서비스 식별자 검증](https://www.rfc-editor.org/rfc/rfc9525.html#section-6) · [RFC 8017 §7.1 · RSAES-OAEP](https://www.rfc-editor.org/rfc/rfc8017.html#section-7.1)

![RSA 키 전달에서는 송신자가 정한 파일 키가 암호화되어 이동한다. ECDHE를 쓰는 TLS 1.3에서는 양쪽이 임시 공개 값을 교환하고 공유 비밀을 계산한다.](image/07_rsa_transport_and_tls13_agreement.png)

## 2. OpenSSL 실습 폴더와 공개키 준비하기

다음 명령은 OpenSSL 3.6 계열용이며 3.6.3에서 확인했다. 첫 터미널에서 임시 폴더를 만들고 경로를 확인한다. `recipient.pem`은 수신자 개인키이고 `recipient.pub.pem`은 여기서 추출한 공개키다. 마지막 명령은 공개키의 모듈러스와 공개 지수만 표시한다. 출력에서 `2048 bit`와 `Exponent: 65537`을 찾을 수 있다. [OpenSSL 3.6 · pkey](https://docs.openssl.org/3.6/man1/openssl-pkey/) · [OpenSSL 3.6 · genpkey](https://docs.openssl.org/3.6/man1/openssl-genpkey/)

```sh
umask 077
rsa_lab_dir=$(mktemp -d)
cd "$rsa_lab_dir" || exit 1
pwd
openssl version
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out recipient.pem
openssl pkey -in recipient.pem -pubout -out recipient.pub.pem
openssl pkey -pubin -in recipient.pub.pem -text_pub -noout
```

뒤의 TLS 실습에서 TCP 연결 주소는 `127.0.0.1:18443`, 인증서에서 확인할 서비스 이름은 `localhost`다. 주소와 포트는 서버에 연결하는 데 쓰고, 이름은 연결한 상대가 의도한 서버인지 확인하는 데 쓴다. 두 번째 터미널도 위에서 출력한 폴더로 이동하면 같은 테스트 인증서를 읽을 수 있다. [OpenSSL 3.6 · s_client](https://docs.openssl.org/3.6/man1/openssl-s_client/) · [RFC 9525 §6 · 서비스 식별자 검증](https://www.rfc-editor.org/rfc/rfc9525.html#section-6)

## 3. 파일 키 암·복호화와 TLS 1.3 핸드셰이크 재현하기

### 32바이트 파일 키가 같은 값으로 돌아오는지 확인하기

`file-key.bin`은 임의로 생성한 32바이트 파일 키다. 공개키로 암호화한 `wrapped.bin`만 수신자에게 보낸다고 생각하면 된다. 양쪽에서 OAEP와 MGF1의 해시를 SHA-256으로 맞춘다. `cmp`가 두 파일의 바이트가 같음을 확인하면 `파일 키 일치`가 출력된다. [OpenSSL 3.6 · pkeyutl](https://docs.openssl.org/3.6/man1/openssl-pkeyutl/) · [RFC 8017 §7.1 · RSAES-OAEP](https://www.rfc-editor.org/rfc/rfc8017.html#section-7.1)

```sh
openssl rand -out file-key.bin 32
openssl pkeyutl -encrypt -pubin -inkey recipient.pub.pem \
  -pkeyopt rsa_padding_mode:oaep -pkeyopt rsa_oaep_md:sha256 \
  -pkeyopt rsa_mgf1_md:sha256 -in file-key.bin -out wrapped.bin
openssl pkeyutl -decrypt -inkey recipient.pem \
  -pkeyopt rsa_padding_mode:oaep -pkeyopt rsa_oaep_md:sha256 \
  -pkeyopt rsa_mgf1_md:sha256 -in wrapped.bin -out recovered.bin
cmp file-key.bin recovered.bin && echo '파일 키 일치'
```

RSA-OAEP로 보호할 수 있는 입력에는 상한이 있다. 2048비트 RSA와 SHA-256이면 최대 `256 − 2 × 32 − 2 = 190`바이트다. 이 예에서 32바이트 파일 키는 들어가고 암호문은 256바이트가 된다. 파일이 커져도 RSA가 처리할 키의 길이는 그대로다. [RFC 8017 §7.1 · RSAES-OAEP](https://www.rfc-editor.org/rfc/rfc8017.html#section-7.1)

### 두 터미널에서 서버 인증과 키 합의 확인하기

첫 터미널에서 `localhost` 이름이 들어간 하루짜리 자체 서명 인증서를 만들고 테스트 서버를 실행한다. 이번에는 TLS 서명용 RSA 키를 별도로 만든다. 서버는 루프백에서 연결 한 번을 받으면 종료한다. [OpenSSL 3.6 · s_server](https://docs.openssl.org/3.6/man1/openssl-s_server/) · [OpenSSL 3.6 · req](https://docs.openssl.org/3.6/man1/openssl-req/)

```sh
openssl req -x509 -newkey rsa:2048 -noenc -days 1 \
  -subj '/CN=localhost' -addext 'subjectAltName=DNS:localhost' \
  -keyout tls-key.pem -out localhost.pem
openssl s_server -accept 127.0.0.1:18443 -tls1_3 -groups X25519 \
  -cert localhost.pem -key tls-key.pem -www -naccept 1
```

두 번째 터미널에서는 2절의 실습 폴더에서 아래 명령을 실행한다. 이 테스트 인증서를 신뢰 기준으로 명시하고, 인증서의 서비스 이름도 검사한다. `-verify_return_error`를 사용하므로 인증서 검증에 실패하면 연결을 중단한다. [OpenSSL 3.6 · s_client](https://docs.openssl.org/3.6/man1/openssl-s_client/)

```sh
openssl s_client -connect 127.0.0.1:18443 -servername localhost \
  -CAfile localhost.pem -verify_hostname localhost -verify_return_error \
  -tls1_3 -groups X25519 -brief </dev/null
```

실행 결과에서 `Verification: OK`와 `Verified peername: localhost`를 먼저 본다. `Peer Temp Key: X25519`는 공유 비밀을 계산한 임시 키를, `Signature type: rsa_pss_rsae_sha256`은 서버가 핸드셰이크 기록에 서명한 방식을 가리킨다. 양쪽은 `Finished`로 핸드셰이크 기록과 파생한 키를 확인한다. 메시지 순서는 [TLS 1.3 흐름도](03_understanding_web_pki_and_tls.md#2-tls-13에서-키-합의-서명과-대칭키를-함께-쓰기)에서 볼 수 있다. [RFC 9846 §2 · TLS 1.3 핸드셰이크](https://www.rfc-editor.org/rfc/rfc9846.html#section-2) · [RFC 9846 §4.4.3 · CertificateVerify](https://www.rfc-editor.org/rfc/rfc9846.html#section-4.4.3) · [RFC 9846 §4.4.4 · Finished](https://www.rfc-editor.org/rfc/rfc9846.html#section-4.4.4) · [OpenSSL 3.6 · s_client](https://docs.openssl.org/3.6/man1/openssl-s_client/)

## 4. 작은 수로 RSA의 거듭제곱 따라가기

2절 공개키 출력의 `Modulus`가 `n`, `Exponent`가 `e`다. 두 소수로 만든 RSA에서 `n = p × q`다. 손계산을 위해 `p = 5`, `q = 11`을 택하면 `n = 55`이고, `p − 1`과 `q − 1`의 최소공배수는 `20`이다. 공개 지수 `e = 3`과 개인 지수 `d = 7`을 곱하면 `21`이므로, `e × d`를 `20`으로 나눈 나머지가 `1`이라는 키 조건을 만족한다. [RFC 8017 §3 · 공개키와 개인키의 조건](https://www.rfc-editor.org/rfc/rfc8017.html#section-3) · [OpenSSL 3.6 · pkey](https://docs.openssl.org/3.6/man1/openssl-pkey/)

![정수 7을 세제곱해 55로 나눈 나머지는 13이다. 13을 일곱제곱해 같은 방식으로 나머지를 구하면 7로 돌아온다.](image/07_rsa_modular_round_trip.png)

암호화는 `7³ mod 55 = 343 mod 55 = 13`이다. 복호화도 큰 수를 그대로 계산할 필요가 없다. `13² mod 55 = 4`, `13⁴ mod 55 = 16`이므로 `13⁷ mod 55 = (16 × 4 × 13) mod 55 = 7`이다. 여기서 `mod`는 나눈 나머지를 뜻한다. 손계산은 RSA의 정수 연산만 보여 준다. 3절에서 쓴 OAEP는 임의의 시드를 넣어 메시지를 인코딩한 뒤 이 연산을 적용한다. [RFC 8017 §5.1 · RSA의 모듈러 거듭제곱](https://www.rfc-editor.org/rfc/rfc8017.html#section-5.1) · [RFC 8017 §7.1 · RSAES-OAEP](https://www.rfc-editor.org/rfc/rfc8017.html#section-7.1)
