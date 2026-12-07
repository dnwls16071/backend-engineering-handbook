# 대칭키 암호화와 블록 암호 운용 모드

## 1. 암호화로 무엇을 보장할지 정하기

주문 메시지를 보낼 때는 세 가지 질문을 구분한다. 누가 주문 내용을 읽을 수 있는가(**기밀성**)? 주문 금액이 전송 중 바뀌었는가(**무결성**)? 이 메시지를 해당 비밀 키를 가진 쪽이 만들었는가(**메시지 인증**)? 금액을 숨기는 요구와 위조·변조를 검출하는 요구를 함께 만족시키는 방식이 인증 암호화다.

**공식 문서** [RFC 5116 §1–1.1](https://www.rfc-editor.org/rfc/rfc5116.html#section-1)

## 2. 같은 비밀 키로 주문을 암호화하고 검증하기

**대칭키 암호화**에서는 송신자와 수신자가 비밀 키를 공유한다. AES-GCM을 예로 들면 송신자는 키, 논스, 주문 본문을 입력해 암호문과 인증 태그를 만든다. 같은 키로 새 주문을 암호화할 때마다 서로 다른 논스를 사용한다.

![송신자가 암호문과 태그를 보내면 수신자가 태그를 검증한다. 검증에 성공한 경로에서만 복호화한 평문을 사용한다.](image/02_aes_gcm_encrypt_and_verify.png)

수신자는 같은 키와 논스로 암호문과 태그를 검증한다. 인증 복호화의 결과는 평문 또는 실패다. 애플리케이션은 검증에 성공한 주문만 처리한다.

**공식 문서** [RFC 5116 §2.1, §5.1](https://www.rfc-editor.org/rfc/rfc5116.html#section-5.1) · [RFC 5116 §2.2](https://www.rfc-editor.org/rfc/rfc5116.html#section-2.2)

## 3. XOR와 일회용 패드로 복호화 원리 이해하기

**XOR**(⊕)는 두 비트가 다를 때 1이 된다. 평문 `1010`에 패드 `0110`을 XOR하면 암호문은 `1100`이다. 여기에 같은 패드를 다시 XOR하면 `1100 ⊕ 0110 = 1010`으로 원래 값이 돌아온다.

![4비트 메시지의 암호화와 복호화 예시. 패드 0110을 XOR할 때마다 가운데 두 비트가 뒤집혀 1010에서 1100으로, 다시 1010으로 돌아온다.](image/04_xor_pad_round_trip.png)

**일회용 패드**(OTP)는 평문과 길이가 같고 평문과 독립인 균등 무작위 비밀 패드를 한 번만 사용한다. 그러면 암호문을 관찰해도 같은 길이의 평문 후보들에 대한 확률은 달라지지 않는다. 매번 메시지만큼 긴 새 비밀을 양쪽에 안전하게 나눠야 한다는 점이 사용상의 제약이다.

**참고** [MIT 6.857 (2003) §1 · One-Time Pad](https://web.mit.edu/6.857/OldStuff/Fall03/handouts/L04-unconditional.pdf) · [MIT 6.857 (2003) §1.1–1.2 · Perfect Secrecy와 패드 재사용](https://web.mit.edu/6.857/OldStuff/Fall03/handouts/L04-unconditional.pdf)

## 4. AES로 16바이트 블록 변환하기

**AES**는 16바이트(128비트)를 한 블록으로 처리한다. AES-128·192·256에서 숫자는 키의 비트 수다. 세 방식은 블록 크기가 같고 각각 10·12·14라운드를 수행한다.

AES는 16바이트를 4행 4열에 배치하고 라운드 키를 먼저 XOR한다. 이후 `SubBytes`가 각 바이트를 치환하고, `ShiftRows`가 행마다 다른 칸 수만큼 순환 이동시킨다. `MixColumns`는 각 열의 네 바이트를 섞고, `AddRoundKey`는 그 라운드의 키를 XOR한다. 마지막 라운드에서는 `MixColumns`를 생략한다.

![AES-128 첫 라운드의 네 단계. 4행 4열 격자에서 바이트 치환, 행 이동, 열 혼합, 라운드 키 XOR의 결과를 차례로 보여 준다.](image/04_aes_round_state.png)

처음 두 격자의 둘째 행을 왼쪽부터 읽어 보자. 치환 직후의 `08 28 74 4A`가 행을 한 칸 밀면 `28 74 4A 08`이 된다. 맨 앞에 있던 `08`이 행 끝으로 돌아간다.

**공식 문서** [NIST FIPS 197 (2023) §3.4, §5 · 상태 배열과 라운드 수](https://nvlpubs.nist.gov/nistpubs/FIPS/NIST.FIPS.197-upd1.pdf) · [NIST FIPS 197 (2023) §5.1 · 알고리즘 1과 네 가지 변환](https://nvlpubs.nist.gov/nistpubs/FIPS/NIST.FIPS.197-upd1.pdf) · [NIST AES-128 계산 예제 · 첫 블록의 1라운드](https://csrc.nist.gov/CSRC/media/Projects/Cryptographic-Standards-and-Guidelines/documents/examples/AES_Core128.pdf)

## 5. ECB에서 반복되는 평문 블록 알아보기

**ECB**는 각 평문 블록을 같은 키로 독립적으로 암호화한다. 예를 들어 16바이트 블록 세 개가 `A | B | A`라면 AES-ECB 암호문은 `X | Y | X`가 된다. `A`의 내용을 몰라도 첫 블록과 셋째 블록이 같다는 사실을 읽을 수 있다. 키 길이를 늘려도 같은 입력에 같은 출력을 내는 ECB의 규칙은 그대로다.

![평문 블록 A, B, A를 같은 키로 ECB 암호화하면 X, Y, X가 된다. 첫째와 셋째 블록이 같은 위치를 색과 문자로 표시했다.](image/04_ecb_repeated_blocks.png)

**공식 문서** [NIST SP 800-38A (2001) §6.1 · Electronic Codebook](https://nvlpubs.nist.gov/nistpubs/Legacy/SP/nistspecialpublication800-38a.pdf)

## 6. CBC와 CTR의 블록 의존성 비교하기

![두 평문 블록의 암호화 흐름. ECB의 두 경로는 독립적이고, CBC는 IV와 첫 암호문을 차례로 XOR 입력에 사용한다. CTR은 서로 다른 카운터를 AES로 암호화한 뒤 각 평문과 XOR한다.](image/04_ecb_cbc_ctr_block_encryption.png)

두 번째 블록을 따라가면 차이가 드러난다. ECB는 평문을 곧바로 AES에 넣고, CBC는 평문과 첫 번째 암호문을 XOR한 값을 넣는다. CTR은 두 번째 카운터를 AES에 넣은 뒤 그 출력을 평문과 XOR한다.

**CBC**는 첫 평문 블록을 예측할 수 없는 초기화 벡터(IV)와 XOR한 뒤 암호화한다. 둘째 블록부터는 직전 암호문 블록이 IV의 자리를 대신한다. 따라서 한 메시지 안에서는 앞 블록의 암호화가 끝나야 다음 블록을 암호화할 수 있다. 복호화할 때는 암호문 블록들이 이미 주어져 있으므로 각 블록의 AES 역변환을 병렬로 계산할 수 있다.

**CTR**은 카운터 블록을 AES로 암호화해 키스트림을 만들고, 이를 평문과 XOR한다. 각 블록에 쓸 카운터를 알면 앞 블록의 결과를 기다릴 필요가 없어 암호화와 복호화 모두 병렬로 처리할 수 있다. 같은 키를 쓰는 모든 메시지에서 카운터 블록이 한 번이라도 겹치면 해당 위치의 키스트림이 반복된다.

**공식 문서** [NIST SP 800-38A §6.1, §6.2, §6.5 · 그림 1, 2, 5](https://nvlpubs.nist.gov/nistpubs/Legacy/SP/nistspecialpublication800-38a.pdf) · [NIST SP 800-38A (2001) §6.2, 부록 C · Cipher Block Chaining과 IV](https://nvlpubs.nist.gov/nistpubs/Legacy/SP/nistspecialpublication800-38a.pdf) · [NIST SP 800-38A (2001) §6.5, 부록 B · Counter와 카운터 블록의 고유성](https://nvlpubs.nist.gov/nistpubs/Legacy/SP/nistspecialpublication800-38a.pdf)
