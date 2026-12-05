# 메시지 인증과 키 파생으로 이해하는 종단간 파일 암호화

## 1. MAC과 HMAC으로 변경을 검출하고 AES-GCM으로 내용까지 숨기기

보낸 보고서의 금액이 `10만 원`에서 `100만 원`으로 바뀌었는지 수신자가 확인하려 한다. **메시지 인증 코드**(MAC)는 송신자가 비밀 키와 메시지로 계산한 짧은 값인 태그를 이용한다. 수신자는 공유 키로 받은 메시지의 태그를 다시 계산해 비교한다. 키를 공유한 양쪽 모두 유효한 태그를 만들 수 있으므로, 태그만으로 두 사람 중 누가 작성했는지 가릴 수는 없다. [RFC 5116 §1.1 · 기밀성과 메시지 인증](https://www.rfc-editor.org/rfc/rfc5116.html#section-1.1) · [RFC 2104 §2 · HMAC의 구성](https://www.rfc-editor.org/rfc/rfc2104.html#section-2)

**HMAC**은 해시 함수로 MAC을 만드는 방식이다. HMAC-SHA-256은 키를 블록 길이에 맞춰 안쪽 패드와 결합한 뒤 메시지와 함께 해시한다. 그 결과를 바깥쪽 패드와 결합한 키로 한 번 더 해시해 태그를 만든다. 원문과 HMAC 태그를 함께 전송하면 중계자는 금액을 읽을 수 있다. [RFC 2104 §2 · HMAC의 구성](https://www.rfc-editor.org/rfc/rfc2104.html#section-2)

![HMAC을 붙여 보내는 예에서는 서버가 파일 원문을 본다. AES-GCM을 사용하면 서버는 암호문, 태그, 논스를 받으며 수신자가 태그를 검증한다.](image/06_hmac_and_aes_gcm.png)

**AES-GCM**은 파일을 암호화하면서 인증 태그를 만든다. 평문으로 전송할 헤더도 연관 데이터(AAD)에 넣으면 그 바이트가 바뀌었는지 검증할 수 있다. 같은 키에서는 암호화할 때마다 고유한 논스(IV)를 사용한다. 수신자는 인증 복호화가 성공해야 파일을 열고, 실패하면 평문을 사용하지 않는다. [RFC 5116 §5.1 · AES-GCM과 논스 재사용](https://www.rfc-editor.org/rfc/rfc5116.html#section-5.1) · [RFC 5116 §2.2 · 인증 복호화의 결과](https://www.rfc-editor.org/rfc/rfc5116.html#section-2.2) · [RFC 5116 §2.1 · 연관 데이터를 포함한 인증 암호화](https://www.rfc-editor.org/rfc/rfc5116.html#section-2.1)

## 2. PBKDF2와 scrypt로 암호 문구에서 키 파생하기

사용자가 기억하는 암호 문구로 파일을 다시 열려면 두 기기에서 같은 키를 얻어야 한다. **PBKDF2**는 암호 문구, 솔트, 반복 횟수, 의사난수 함수와 출력 길이가 같으면 같은 키를 만든다. 이 예에서 솔트는 파일을 처음 만들 때 뽑는 공개 난수다. 파일을 다시 열 때 필요하므로 설정과 함께 보관한다. [RFC 8018 §5.2 · PBKDF2](https://www.rfc-editor.org/rfc/rfc8018.html#section-5.2) · [RFC 8018 §4.1 · 솔트](https://www.rfc-editor.org/rfc/rfc8018.html#section-4.1)

![파일을 만들 때는 새 솔트로 키를 파생하고, 열 때는 저장된 솔트와 설정에 같은 암호 문구를 입력해 키를 재현한다.](image/06_password_key_derivation.png)

PBKDF2는 보통 HMAC을 반복해 암호 문구 후보 하나를 확인하는 데 필요한 연산을 늘린다. **scrypt**는 중간값을 메모리에 저장하고 다시 읽도록 설계했다. `N`은 CPU·메모리 비용, `r`은 블록 크기, `p`는 병렬화 매개변수다. 기기의 메모리가 제한적이면 실행 시간과 함께 메모리 사용량도 측정해야 한다. [RFC 7914 §2 · scrypt의 비용 매개변수](https://www.rfc-editor.org/rfc/rfc7914.html#section-2) · [RFC 8018 §5.2 · PBKDF2](https://www.rfc-editor.org/rfc/rfc8018.html#section-5.2) · [RFC 7914 §5 · 메모리를 사용하는 ROMix](https://www.rfc-editor.org/rfc/rfc7914.html#section-5)

강의 제목의 ‘1.2초’는 모든 기기에 적용할 설정값으로 쓸 수 없다. 처리 시간은 기기와 파라미터에 따라 달라지므로 지원할 기기에서 파일을 열 때 허용할 지연을 정하고 측정한다. KDF는 문구 하나를 시험하는 비용을 높인다. 흔한 문구에서 256비트 키를 뽑아도 원래 문구를 추측하기 쉬운 문제는 남는다. [RFC 8018 §4.2 · 반복 횟수와 허용 지연](https://www.rfc-editor.org/rfc/rfc8018.html#section-4.2) · [RFC 7518 §8.8 · 암호 문구의 강도](https://www.rfc-editor.org/rfc/rfc7518.html#section-8.8)

## 3. 두 기기 사이에서 보고서 파일을 암호화해 전달하기

**종단간 암호화**(E2EE)의 예로, 송신 기기에서 보고서 하나를 잠그고 수신 기기에서 여는 앱을 설계해 보자. 두 기기는 충분히 강한 암호 문구를 별도의 안전한 경로로 미리 공유했다고 가정한다. 아래 예시는 JWE(JSON Web Encryption) 형식을 사용한다. 보고서에 쓰는 무작위 키를 **파일 키**라고 하고, 문구에서 파생해 파일 키를 보호하는 키를 **키 암호화 키**라고 한다. [RFC 7518 §4.8 · PBES2로 파일 키 감싸기](https://www.rfc-editor.org/rfc/rfc7518.html#section-4.8) · [RFC 7516 §5.1 · JWE 암호화 절차](https://www.rfc-editor.org/rfc/rfc7516.html#section-5.1) · [RFC 7518 §8.8 · 암호 문구의 강도](https://www.rfc-editor.org/rfc/rfc7518.html#section-8.8)

![송신 기기에서 파일을 암호화하고 파일 키를 감싼다. 서버는 JWE 묶음을 전달하고 수신 기기는 같은 문구로 파일 키를 복원한 뒤 인증 복호화한다.](image/06_end_to_end_file_encryption.png)

1. **송신 기기에서 잠근다.** 보고서마다 무작위 256비트 파일 키를 생성한다. `enc=A256GCM`으로 이 키와 96비트 논스를 사용해 보고서 바이트를 암호화하고 128비트 태그를 얻는다. `alg=PBES2-HS256+A128KW`는 암호 문구에서 PBKDF2-HMAC-SHA-256으로 128비트 키 암호화 키를 파생해 파일 키를 감싼다는 뜻이다. [RFC 7518 §4.8 · PBES2로 파일 키 감싸기](https://www.rfc-editor.org/rfc/rfc7518.html#section-4.8) · [RFC 7518 §5.3 · JWE의 AES-GCM](https://www.rfc-editor.org/rfc/rfc7518.html#section-5.3) · [RFC 7516 §5.1 · JWE 암호화 절차](https://www.rfc-editor.org/rfc/rfc7516.html#section-5.1)

2. **서버가 전달한다.** JWE Compact의 다섯 필드는 보호 헤더, 감싼 파일 키, 논스, 파일 암호문, 인증 태그다. 보호 헤더에는 알고리즘 이름, 솔트 입력(`p2s`), 반복 횟수(`p2c`)가 들어간다. 서버도 이 헤더를 읽을 수 있고, 수신자는 그 인코딩을 AAD로 검증한다. 암호 문구와 풀린 파일 키는 양 끝 기기에서만 사용한다. [RFC 7516 §3.1 · JWE Compact의 다섯 필드](https://www.rfc-editor.org/rfc/rfc7516.html#section-3.1) · [RFC 7518 §4.8 · PBES2로 파일 키 감싸기](https://www.rfc-editor.org/rfc/rfc7518.html#section-4.8) · [RFC 7516 §5.1 · JWE 암호화 절차](https://www.rfc-editor.org/rfc/rfc7516.html#section-5.1)

3. **수신 기기에서 연다.** 앱이 허용한 알고리즘인지 확인한 뒤 암호 문구와 헤더의 설정으로 키 암호화 키를 다시 파생한다. 파일 키를 풀고, 그 키로 보호 헤더와 암호문에 대한 인증 태그를 검증해 보고서를 복원한다. 문구가 틀려 키를 풀지 못하거나 인증에 실패하면 파일 열기를 중단한다. [RFC 7516 §5.2 · JWE 검증·복호화 절차](https://www.rfc-editor.org/rfc/rfc7516.html#section-5.2) · [RFC 7518 §4.8 · PBES2로 파일 키 감싸기](https://www.rfc-editor.org/rfc/rfc7518.html#section-4.8)
