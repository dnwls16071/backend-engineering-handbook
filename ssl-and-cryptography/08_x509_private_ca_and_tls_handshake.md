# X.509 신뢰 사슬과 로컬 HTTPS 핸드셰이크

## 1. 중간자가 다른 공개키를 보내면 어떻게 알아차릴까?

브라우저가 `https://shop.example`을 열었는데 중간자가 자기 공개키를 내밀었다고 하자. 그 키로 통신을 암호화할 수 있어도 상대가 상점인지는 알 수 없다. 브라우저는 원래 접속하려던 이름을 기준으로 서버 인증서를 검사한다. 신뢰하는 발급 경로가 있고 인증서의 `subjectAltName`(SAN)에 그 이름이 있어야 하며, 연결 상대는 핸드셰이크에서 해당 개인키를 가졌음을 증명해야 한다. [RFC 9525 §6 · 서비스 식별자 검증](https://www.rfc-editor.org/rfc/rfc9525.html#section-6) · [RFC 5280 §6 · 인증 경로 검증](https://www.rfc-editor.org/rfc/rfc5280.html#section-6) · [RFC 9846 §4.4 · 인증 메시지](https://www.rfc-editor.org/rfc/rfc9846.html#section-4.4)

X.509 인증서에는 주체의 공개키, 발급자, 유효 기간, 확장 필드가 있다. 발급자는 이 정보가 담긴 `TBSCertificate`의 DER 인코딩에 서명한다. 서버 인증서를 중간 CA가 발급했다면 클라이언트는 중간 CA의 공개키로 서버 인증서의 서명을 검증하고, 중간 CA의 인증서도 신뢰 앵커까지 검증한다. 루트 CA를 신뢰하는 출발점은 클라이언트에 미리 설정한 신뢰 앵커다. 서버가 자기 서명 루트를 함께 보내는 것만으로 이 신뢰가 생기지는 않는다. [RFC 5280 §6 · 인증 경로 검증](https://www.rfc-editor.org/rfc/rfc5280.html#section-6) · [RFC 5280 §4.1 · 인증서의 필드와 서명 대상](https://www.rfc-editor.org/rfc/rfc5280.html#section-4.1) · [RFC 9846 §4.4.2 · 인증서 목록](https://www.rfc-editor.org/rfc/rfc9846.html#section-4.4.2)

![서버와 중간 CA 인증서는 클라이언트가 이미 신뢰하는 루트로 이어진다. 경로를 확인한 뒤 서버 인증서의 SAN이 기대한 서비스 이름과 일치하는지 확인한다.](image/03_certificate_path_validation_and_san_match.png)

## 2. 발급자 서명과 접속 이름을 따로 검증하기

3절에서 발급할 `server.pem`은 루트가 직접 서명한 리프 인증서다. 아래 검증기는 두 파일을 읽고 **루트 공개키로 리프의 서명 하나**를 검사한다. 발급자 인증서는 첫 번째 인자, 검증할 리프는 두 번째 인자다. 루트의 개인키는 필요하지 않다. 3절에서 두 인증서를 만든 뒤 이 명령을 실행한다. [Ruby OpenSSL · Certificate#verify](https://docs.ruby-lang.org/en/2.6.0/OpenSSL/X509/Certificate.html#method-i-verify) · [RFC 5280 §4.1 · 인증서의 필드와 서명 대상](https://www.rfc-editor.org/rfc/rfc5280.html#section-4.1)

```sh
ruby -ropenssl -e '
  issuer, leaf = ARGV.map { |file| OpenSSL::X509::Certificate.new(File.binread(file)) }
  abort "인증서 서명 불일치" unless leaf.verify(issuer.public_key)
  puts "발급자 공개키로 리프 서명 확인"
' root.pem server.pem
```

서명이 맞아도 유효 기간이 지났거나 서버 인증 용도와 맞지 않거나 접속 이름이 다를 수 있다. `openssl verify`에는 신뢰할 루트, 서버 용도, 기대 이름을 따로 지정한다. 아래 두 명령은 같은 인증서에 대해 이름만 바꾼다. 첫 명령은 `server.pem: OK`, 둘째는 `hostname mismatch`와 실패 종료 상태를 반환한다. [OpenSSL 3.6 · verify](https://docs.openssl.org/3.6/man1/openssl-verify/) · [RFC 5280 §6 · 인증 경로 검증](https://www.rfc-editor.org/rfc/rfc5280.html#section-6) · [RFC 9525 §6 · 서비스 식별자 검증](https://www.rfc-editor.org/rfc/rfc9525.html#section-6)

```sh
openssl verify -show_chain -CAfile root.pem -purpose sslserver \
  -verify_hostname localhost server.pem

openssl verify -CAfile root.pem -purpose sslserver \
  -verify_hostname other.example server.pem
```

![사설 루트가 서명한 동일한 서버 인증서도 기대 이름이 localhost이면 성공하고 other.example이면 이름 검증에 실패한다.](image/08_chain_and_hostname_verification.png)

## 3. 사설 루트 CA에서 localhost 인증서를 발급하고 HTTPS 요청 보내기

첫 터미널에서 실습 폴더를 만들고 그 경로를 기록한다. 실습 루트의 공개 인증서는 `root.pem`, 서명용 개인키는 `root.key`다. `CA:TRUE`와 `keyCertSign`은 인증서를 발급하는 용도를 나타낸다. `pathlen:0`으로 설정한 이 예에서는 중간 CA 없이 서버 인증서에 직접 서명한다. [OpenSSL 3.6 · req](https://docs.openssl.org/3.6/man1/openssl-req/) · [RFC 5280 §4.2 · CA 제약 및 키 용도](https://www.rfc-editor.org/rfc/rfc5280.html#section-4.2)

```sh
umask 077
pki_lab_dir=$(mktemp -d)
cd "$pki_lab_dir" || exit 1
pwd
openssl req -x509 -newkey rsa:2048 -noenc -sha256 -days 2 \
  -subj '/CN=Handbook Lab Root' \
  -addext 'basicConstraints=critical,CA:TRUE,pathlen:0' \
  -addext 'keyUsage=critical,keyCertSign,cRLSign' \
  -keyout root.key -out root.pem
```

서버는 별도의 개인키 `server.key`와 인증서 서명 요청(CSR)을 만든다. CA는 CSR에 담긴 공개키와 자신이 승인한 확장값을 사용해 `server.pem`을 발급한다. `CA:FALSE`는 서버용 리프임을, `serverAuth`는 TLS 서버 인증 용도를, `DNS:localhost`는 인증할 이름을 나타낸다. 발급 후 2절의 서명 및 이름 검증을 실행할 수 있다. [OpenSSL 3.6 · x509](https://docs.openssl.org/3.6/man1/openssl-x509/) · [RFC 5280 §4.2 · CA 제약 및 키 용도](https://www.rfc-editor.org/rfc/rfc5280.html#section-4.2) · [OpenSSL 3.6 · req](https://docs.openssl.org/3.6/man1/openssl-req/)

```sh
openssl req -new -newkey rsa:2048 -noenc -subj '/CN=localhost' \
  -keyout server.key -out server.csr
cat > server.ext <<'EXT'
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=serverAuth
subjectAltName=DNS:localhost
EXT
openssl x509 -req -in server.csr -CA root.pem -CAkey root.key \
  -CAcreateserial -days 1 -sha256 -extfile server.ext -out server.pem
```

첫 터미널에서 서버를 실행한다. HTTPS 서버가 읽는 파일은 리프 인증서와 서버 개인키다. 서버는 `127.0.0.1:18444`에서 연결 하나를 처리하고 종료한다. [OpenSSL 3.6 · s_server](https://docs.openssl.org/3.6/man1/openssl-s_server/)

```sh
openssl s_server -accept 127.0.0.1:18444 -tls1_3 \
  -cert server.pem -key server.key -www -naccept 1
```

두 번째 터미널에서 첫 터미널의 `pwd`가 출력한 폴더로 이동해 요청을 보낸다. TCP 목적지는 `127.0.0.1`이고 SNI와 인증서 검증에 쓸 이름은 `localhost`다. 이번 연결에서만 `-CAfile root.pem`으로 사설 루트를 지정한다. 인증서 검증이 성공하면 테스트 서버가 `HTTP/1.0 200 ok`를 반환한다. [OpenSSL 3.6 · s_client](https://docs.openssl.org/3.6/man1/openssl-s_client/) · [OpenSSL 3.6 · s_server](https://docs.openssl.org/3.6/man1/openssl-s_server/)

```sh
printf 'GET / HTTP/1.0\r\nHost: localhost\r\n\r\n' | \
  openssl s_client -connect 127.0.0.1:18444 -servername localhost \
    -CAfile root.pem -verify_hostname localhost -verify_return_error -tls1_3 -quiet
```

## 4. TLS 1.3 최초 핸드셰이크를 네 단계로 읽기

아래 그림은 임시 (EC)DHE 키 합의와 서버 인증서를 쓰는 최초 연결을 네 단계로 묶은 것이다. 세션 재개, 0-RTT, 재시도, 클라이언트 인증은 생략했다. 그림의 한 화살표에는 여러 TLS 메시지가 들어갈 수 있다. [RFC 9846 §2 · 프로토콜 개요](https://www.rfc-editor.org/rfc/rfc9846.html#section-2)

![클라이언트의 ClientHello, 서버의 ServerHello, 서버의 암호화된 인증 메시지, 클라이언트의 Finished 순서로 교환한 뒤 HTTP 요청을 보낸다.](image/08_tls13_handshake_messages.png)

1. **클라이언트가 제안한다.** `ClientHello`에 지원 버전, 암호 스위트, 임시 공개 값(`key_share`)을 담는다. 이 예에서는 요청할 서비스 이름 `localhost`도 SNI로 보낸다. [RFC 9846 §4.1.2 · ClientHello](https://www.rfc-editor.org/rfc/rfc9846.html#section-4.1.2) · [RFC 9846 §2 · 프로토콜 개요](https://www.rfc-editor.org/rfc/rfc9846.html#section-2) · [OpenSSL 3.6 · s_client](https://docs.openssl.org/3.6/man1/openssl-s_client/)

2. **서버가 선택한다.** `ServerHello`에 선택한 버전과 암호 스위트, 서버의 임시 공개 값이 담긴다. 양쪽은 각자의 임시 개인 값과 상대의 공개 값으로 공유 비밀을 계산하고, 여기서 파생한 키로 이후의 핸드셰이크 메시지를 보호한다. [RFC 9846 §2 · 프로토콜 개요](https://www.rfc-editor.org/rfc/rfc9846.html#section-2) · [RFC 9846 §7.1 · 키 스케줄](https://www.rfc-editor.org/rfc/rfc9846.html#section-7.1)

3. **서버가 신원을 증명한다.** `EncryptedExtensions` 뒤에 `Certificate`, `CertificateVerify`, `Finished`가 온다. CA가 **인증서 발급 시** 만든 서명은 이름과 공개키를 연결한다. 서버가 **이번 연결에서** 만든 `CertificateVerify` 서명은 앞선 핸드셰이크 기록에 연결되며, 클라이언트는 인증서의 공개키로 이를 확인한다. `Finished`는 파생한 키와 핸드셰이크 기록이 일치하는지 검증한다. [RFC 9846 §4.4 · 인증 메시지](https://www.rfc-editor.org/rfc/rfc9846.html#section-4.4) · [RFC 5280 §4.1 · 인증서의 필드와 서명 대상](https://www.rfc-editor.org/rfc/rfc5280.html#section-4.1)

4. **클라이언트가 확인을 마친다.** 클라이언트도 자신의 `Finished`를 보낸 뒤 애플리케이션 트래픽 키로 보호한 HTTP 요청을 보낸다. TLS 레코드는 방향별 키와 AEAD를 사용한다. 이 단계에서 서버의 인증서 개인키로 HTTP 본문을 복호화하는 과정은 없다. [RFC 9846 §2 · 프로토콜 개요](https://www.rfc-editor.org/rfc/rfc9846.html#section-2) · [RFC 9846 §5.2 · TLS 레코드 보호](https://www.rfc-editor.org/rfc/rfc9846.html#section-5.2)
