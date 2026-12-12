# 아멘모아 · AmenMoa

Flutter로 만드는 아멘모아입니다. 로고 시작 화면, 이메일 가입·인증·로그인, 로그인 유지, 홈 / 그룹 / 기도 / 기록 / 프로필을 연결했습니다.

## 실행

Flutter **3.47.9 stable** / Dart **3.13.7** 기준입니다.

```bash
git clone --branch dev https://github.com/nhs0912/amenmoa_front.git
cd amenmoa_front
flutter pub get
flutter run -d chrome --web-port 3000
```

기본 실행은 `moa` 조직의 아멘모아 개발용 Supabase 프로젝트에 연결됩니다. 연결에 사용하는 URL과 publishable key는 공개 클라이언트 설정입니다. secret/service-role 키나 SMTP 비밀번호는 앱에 포함하지 않습니다.

## 이메일 인증 설정

현재 개발 프로젝트에는 Email provider와 **Confirm email**이 켜져 있습니다. 가입 메일은 Supabase의 기본 **인증 링크**를 사용합니다.

- 가입 폼 → 인증 메일 요청 → 메일의 `Confirm email address` 링크 클릭 → 원래 앱의 **인증했어요 · 계속하기** → 서버 확인 후 가입 완료·로그인
- 확인 전 버튼을 눌러도 서버에서 미인증 상태면 홈으로 이동하지 않습니다.
- 가입 때 입력한 비밀번호는 인증 대기 화면의 메모리에만 잠시 유지하며 파일·환경설정·인증 저장소에 저장하지 않습니다. 앱을 종료했다면 이메일 인증 뒤 이메일 로그인으로 이어가면 됩니다.
- 기본 메일 발송은 Supabase가 허용한 프로젝트 팀원의 이메일로 제한됩니다. 처음 테스트할 때는 Supabase 계정에 사용한 이메일을 이용하세요. 일반 사용자를 위한 발송에는 custom SMTP 설정이 필요합니다.
- 무료 프로젝트에서 custom SMTP 없이 메일 템플릿을 편집할 수 없으므로 코드 대신 기본 인증 링크를 사용합니다. SMTP를 연결하면 `supabase/templates/confirmation.html`을 적용하고 아래 code 모드를 사용할 수 있습니다.
- 서버의 Email OTP length는 **8자리**입니다. 코드 모드 입력도 8자리로 맞췄습니다.
- 앱의 가입 인증 타이머는 10분입니다. 메일 링크와 인증번호도 서버에서 10분에 만료되게 하려면 Supabase **Authentication → Sign In / Providers → Email → Email OTP expiration**에서 **600초**로 설정합니다. 이 값은 같은 프로젝트의 비밀번호 재설정, 이메일 변경 등 다른 이메일 인증 링크에도 적용됩니다.

가입 인증 링크는 웹의 `/auth/email-confirmed/`에서 인증 결과를 보여줍니다. 다른 기기나 Gmail 안에서 열어도 표시되며, 인증이 완료됐다면 가입을 시작한 화면에서 **인증했어요 · 계속하기**를 누릅니다. `www.amenmoa.com`에서 가입을 시작한 브라우저로 링크를 열면 결과 화면에서 **이 기기에서 가입 계속하기**도 선택할 수 있습니다. 추가 배포 도메인은 Supabase **Authentication → URL Configuration → Redirect URLs**에 인증 완료 페이지 주소를 등록합니다.

```bash
flutter run -d chrome --web-port 3000
flutter run -d emulator-5554
```

다른 Supabase 프로젝트를 쓰거나 메일 템플릿 방식을 바꿀 때만 `config/auth.example.json`을 `config/auth.local.json`으로 복사해 공개 설정을 변경합니다. `EMAIL_VERIFICATION_METHOD`는 기본 `link`이며 custom SMTP와 코드 메일 템플릿을 설정한 경우 `code`로 지정합니다. 이전 프로젝트의 anon key는 `SUPABASE_ANON_KEY`로도 지원합니다.

```bash
flutter run -d chrome --web-port 3000 --dart-define-from-file=config/auth.local.json
flutter build web --release --dart-define-from-file=config/auth.local.json
```

로컬 설정 파일은 Git에서 제외됩니다. SMTP 비밀번호와 Supabase secret/service-role 키는 이 파일이나 앱 코드에 넣지 않습니다.

공식 설정 문서: [이메일 템플릿](https://supabase.com/docs/guides/auth/auth-email-templates), [SMTP](https://supabase.com/docs/guides/auth/auth-smtp), [세션 유지](https://supabase.com/docs/guides/auth/sessions).

## 긴급 웹 업데이트

보안 또는 기능 문제를 수정할 때 [config/web-release-policy.json](config/web-release-policy.json)의 `forceUpdate`를 `true`로 바꾸고 `dev` 브랜치에 반영합니다. 자동 배포 뒤 구버전 앱에 필수 업데이트 안내가 나타나며, 업데이트 전에는 안내를 닫을 수 없습니다. 이 설정은 일반 `dev` 배포에도 계속 적용됩니다. 문제가 해결되어 필수 업데이트를 해제할 때는 값을 `false`로 바꾸고 다시 배포합니다.

열려 있는 앱은 최대 1분 간격으로 새 배포를 확인하고, 다시 열 때도 확인합니다. 기도 타이머가 실행 중이거나 인증 콜백을 처리 중이면 해당 작업을 마친 뒤 업데이트를 안내합니다. 오프라인 기기는 연결 후 앱을 열어야 업데이트를 받을 수 있습니다. 필수 업데이트 안내는 현재 버전의 업데이트 검사 코드를 포함한 웹앱부터 적용됩니다.

## 가입·로그인 흐름

- 앱을 새로 실행하면 네이티브 로고에 이어 Flutter 시작 화면을 최소 1.6초 표시합니다.
- 저장한 세션이 유효하면 홈을 엽니다. 토큰이 만료되었으면 갱신하고, 서버에서 인증된 이메일 계정인지 확인합니다.
- 비로그인이면 **아멘모아 시작하기**로 이동합니다.
- **이메일로 로그인**: 이메일과 비밀번호를 입력합니다.
- **이메일로 가입**: 이메일·비밀번호(8자 이상)·비밀번호 확인을 입력하고 이메일 중복 확인이 통과하면 인증 메일을 요청합니다.
- **이메일 인증**: 기본 링크 모드에서는 메일의 인증 링크를 누른 뒤 앱에서 확인합니다. 코드 모드에서는 8자리 인증코드를 입력합니다. 서버 인증이 성공한 경우에만 홈을 열고 로그인 상태를 저장합니다.
- 아직 인증하지 않은 계정으로 로그인하면 인증 화면으로 이동합니다. 메일을 새로 보내면 10분 타이머가 시작되고, 같은 메일을 다시 요청하는 버튼은 60초 뒤 다시 열립니다. 이메일 주소를 수정할 때는 비밀번호를 다시 입력합니다.
- **프로필 → 설정 → 로그아웃**: 이 기기의 저장 세션과 메모리 세션을 해제하고 아멘모아 시작하기로 돌아옵니다. 로그아웃 뒤 재실행해도 자동 로그인되지 않습니다.
- **기기 저장 모드로 둘러보기**: 계정 로그인 없이 기존 기능을 확인합니다. 프로필의 **로그인 화면으로**에서 돌아갈 수 있습니다.

비밀번호와 인증코드는 앱 저장소에 저장하지 않습니다. 네이티브에서는 Keychain/Keystore 기반 저장소에 인증 세션을 보관합니다. 웹은 HTTPS(또는 localhost)와 브라우저 보안 저장소 구현을 사용하며 네이티브 Keychain과 같은 격리는 제공하지 않습니다. 네트워크 일시 오류로 갱신에 실패해도 저장한 refresh token을 지우지 않고 재시도합니다. 로그아웃, 서버의 세션 취소, 갱신 토큰 만료 시에는 다시 로그인해야 합니다.

## Spring 로그인 전환

이메일 계정은 앱에서 Supabase 이메일과 비밀번호로 로그인할 때 Spring 로그인용 해시를 같은 MySQL 회원에 저장합니다. 기존에 자동 로그인 중인 사용자는 한 번 로그아웃하고 이메일과 비밀번호로 다시 로그인하면 준비됩니다. SNS 전용 계정은 로그인 후 10분 안에 **프로필 → 이메일 로그인 비밀번호**에서 설정할 수 있습니다. Spring 모드에서도 기존 MySQL 회원과 계정에 저장한 기도 기록을 사용합니다.

전환 전 Spring 서버에 기존 `AUTH_JWT_SECRET`과 Redis 연결을 준비하고, 서버 환경과 Flutter 빌드에서 각각 `AUTH_MODE=spring`을 설정합니다. 현재 앱과 서버의 인증 모드는 모두 `supabase`입니다.

로컬 Chrome에서 테스트할 때는 먼저 Spring Boot를 8080 포트에서 실행합니다. Flutter 웹을 3000 포트에서 실행하면 기본적으로 같은 호스트의 8080 포트를 사용합니다. 백엔드 주소가 다르면 `API_BASE_URL`을 지정합니다.

```sh
flutter run -d chrome --web-port 3000 --dart-define=API_BASE_URL=http://localhost:8080
```

## 가입 이메일 중복 확인

가입 이메일 입력이 **1초 동안 멈추면** 앞뒤 공백을 제외한 주소를 중복 확인합니다. 형식이 잘못되었거나 IME로 글자를 조합 중이면 조회하지 않습니다. 새 입력은 대기를 다시 시작하고, 이전 요청의 늦은 응답이나 화면 종료 후 응답은 무시합니다. 이메일 주소를 클라이언트에서 임의로 소문자로 바꾸지 않으며 정규화 기준은 서버가 결정합니다.

조회 중에는 입력창의 스피너와 **이메일 중복 확인 중…**을 표시합니다. 통과하면 초록 테두리·체크 아이콘과 함께 **인증 메일 보내기** 버튼을 활성화하고, 중복·조회 오류는 빨간 테두리와 비활성 버튼으로 표시합니다. 비밀번호 확인의 키보드 완료 버튼으로도 검사를 건너뛸 수 없습니다. 10초 응답 지연이나 오류는 다시 확인할 수 있습니다. 로그인 화면에서 가입으로 이동하거나 인증 화면에서 이메일 주소를 수정해도 동일한 검사기를 사용합니다.

중복 확인은 Spring Boot의 `POST /api/v1/auth/email-availability`를 사용합니다. Supabase 모드에서 쓰려면 동일한 프로젝트에 백엔드의 이메일 조회 SQL을 적용하고 백엔드 환경에 `SUPABASE_SECRET_KEY`를 설정합니다. 가입 가능 여부는 Supabase에서 조회하고, Redis는 15초 동안 최근 중복 결과를 재사용합니다. 최종 이메일 고유성은 인증 백엔드에서 검증합니다.

## 닉네임 설정

이메일 인증 또는 SNS 인증 뒤 로그인 세션에 닉네임이 없으면 **어떻게 불러드릴까요?** 화면에서 닉네임을 먼저 설정합니다. 기존 계정도 닉네임을 설정하지 않았다면 자동 로그인 복원 후 같은 화면을 거칩니다. 닉네임이 이미 있는 계정은 홈으로 바로 이동합니다.

닉네임은 앞뒤 공백을 제외해 **2~20자**로 입력하며 한글과 이모지도 사용자에게 보이는 글자 수로 셉니다. 제어 문자·줄바꿈은 허용하지 않습니다. 저장에 실패하면 입력 화면에 오류를 표시하고 홈으로 넘어가지 않습니다.

닉네임은 인증된 Supabase 사용자 ID에 연결된 MySQL 회원 프로필에 저장합니다. 이전에 Supabase 프로필에 저장한 닉네임은 해당 이름을 사용할 수 있을 때 서버가 회원 프로필에 등록합니다. 기존 닉네임이 이미 등록된 이름과 겹치면 새 닉네임을 설정합니다.

닉네임 입력이 **1초 동안 멈추면** 중복 확인을 시작합니다. 새 입력은 대기 시간을 다시 시작하며 한글 등 IME 조합 중에는 조회하지 않습니다. 입력이 바뀌거나 화면을 닫으면 이전 요청의 응답은 무시합니다. 조회 중에는 진행 표시와 안내를, 통과하면 초록 테두리와 체크 아이콘을 표시합니다. 중복 또는 조회 오류는 빨간 테두리와 안내로 표시합니다. 현재 입력이 통과한 경우에만 **닉네임 저장** 버튼을 활성화합니다. 프로필 수정에서 기존 닉네임을 유지하면 다시 조회하지 않고 저장할 수 있습니다.

개발 웹에서는 같은 도메인의 백엔드에서 `POST /api/v1/users/nickname-availability`로 확인하고 `PUT /api/v1/me/nickname`으로 저장합니다. 두 요청은 로그인 토큰을 사용합니다. 서버는 대소문자와 유니코드를 정규화해 중복을 확인하고, 본인의 기존 닉네임은 사용할 수 있다고 응답합니다. 동시에 같은 닉네임을 저장하면 MySQL의 고유 제약이 중복을 차단합니다.

설정한 닉네임은 홈 인사와 프로필에 표시됩니다. **프로필 → 닉네임 수정**에서 바꾸면 서버에 저장하고, 앱을 다시 실행할 때 회원 프로필에서 이름을 가져옵니다. 기기 저장 모드는 기존 기기 프로필 이름을 사용합니다.

이 단계는 모든 인증 경로가 사용하는 공통 진입점에 적용했습니다. 현재 실제 서비스에 연결된 인증 방법은 이메일이며, SNS 제공자별 로그인 설정은 별도 연결이 필요합니다.

## 기도 타이머

**프로필 → 설정 → 기도 타이머**에서 `경과 시간` 또는 `남은 시간`을 선택합니다. 남은 시간 모드에서는 목표 시간을 고를 수 있으며, 0초에 도달하면 목표 시간을 기록할 수 있습니다. 화면 잠금이나 백그라운드에서 지나간 시간은 다시 앱을 열면 반영됩니다.

iPhone 앱에서 **잠금 화면에 기도 타이머 표시**를 켜면 iOS 16.2 이상에서 Live Activity를 시작합니다. 다이내믹 아일랜드를 지원하는 기기에서는 그곳에도 표시됩니다. 잠금 화면에는 일반 타이머 이름을 표시합니다. iPhone의 Live Activities 설정이 허용되어 있어야 합니다. 웹에서는 타이머가 앱을 벗어난 동안의 경과를 계산하고, 잠금 화면 표시는 iOS 앱에서 제공합니다.

개발 서버를 사용하는 네이티브 앱 빌드는 `--dart-define=API_BASE_URL=https://amenmoa-dev.duckdns.org`를 사용합니다. [iOS 빌드·배포 안내](https://docs.flutter.dev/deployment/ios)

## 기도 기록

로그인 후 타이머나 직접 입력으로 남긴 기도 기록은 Spring Boot를 통해 MySQL에 계정별로 저장됩니다. 같은 계정으로 로그인하면 다른 기기에서도 달력 표시와 누적 시간을 확인할 수 있습니다. 로그인 계정의 이전 기기 기록은 해당 기기에서 앱을 열면 자동으로 이전합니다. 서버가 이전을 확인할 때까지 기존 기록을 유지하며, 서버는 같은 기록을 한 번만 반영합니다.

둘러보기에서 작성한 기도 기록과 개인 표시 설정·예약은 기기에 저장합니다. 서버 연결이 끊기면 기록 화면이나 저장 화면에서 다시 시도할 수 있습니다. 연결이 복구되어 저장이 완료되기 전에 앱을 종료하면 현재 입력 내용은 복구되지 않습니다.

## 앱 알림과 웹 푸시

홈 상단의 종 버튼에서 모임 초대, 댓글·답글, 초대받은 기도방 시작 알림을 보고 읽음 처리할 수 있습니다. **프로필 → 설정 → 알림**에서 푸시 종류와 이 기기의 웹 푸시 수신을 설정합니다. 모임 초대 푸시는 기본으로 선택되고 댓글·답글과 기도방 시작 푸시는 선택 후 발송됩니다.

iPhone과 iPad에서는 iOS/iPadOS 16.4 이상에서 아멘모아를 홈 화면에 추가한 뒤 열어 웹 푸시를 켭니다. Android에서는 Chrome에서 사이트 알림을 허용합니다. 수신을 확인하려면 두 테스트 계정으로 로그인하고 한 계정에서 다른 계정을 새 모임에 초대합니다. 받는 기기에서 앱을 닫은 상태로 알림이 도착하고, 누르면 앱의 알림함에서 초대를 수락하거나 거절할 수 있는지 확인합니다.

## 남은 기능

카카오 / Google / Apple 로그인, 비밀번호 초기화, QR 초대, 친구 약속·톡톡, 실시간 기도방, 그룹 공동 목표 집계와 개인 예약 알림은 아직 연결되지 않았습니다. 둘러보기 모드의 그룹과 기도방은 예시입니다. 개인 예약을 저장해도 기기 알림을 발송하지 않습니다. 타이머는 종료 시 저장되며 앱 강제 종료 시 진행 중인 시간은 복구되지 않습니다.

## 플랫폼 실행

```bash
flutter doctor
flutter devices
flutter run -d <device-id> --dart-define-from-file=config/auth.local.json
```

iOS는 Xcode, Android는 Android SDK가 필요합니다. iPhone 실기기는 개발자 서명도 필요합니다. iOS 빌드 중 `resource fork, Finder information, or similar detritus not allowed`가 나오면 Documents/iCloud의 파일 속성 때문에 엔진 서명이 실패했을 수 있으므로 동기화되지 않는 개발 폴더에 새로 clone하세요.

시작 로고는 제공된 스토리보드의 원본 이미지를 사용합니다. Android 12 이상·이전 버전과 iOS LaunchScreen에 같은 로고·크림색 배경을 적용했습니다. 입력 폼은 SafeArea와 스크롤·키보드 여백을 사용합니다.

## 검사

```bash
dart format --output=none --set-exit-if-changed lib test
dart analyze lib test
flutter test
flutter build web --release
flutter build apk --debug
```

화면·입력 검증·인증 흐름은 테스트용 인증 저장소로 검증하며, 실제 메일 수신·링크 인증의 최종 확인에는 사용자의 실제 가입과 메일 확인이 필요합니다. 테스트는 가짜 성공을 제품에 사용하지 않습니다.

### 소셜 로그인 연결

기존 계정으로 로그인한 뒤 프로필에서 제공자의 **계정 연결**을 누르면 Supabase가 그 계정에 로그인 수단을 추가합니다. MySQL은 기존 `accounts.id`와 고유한 `supabase_user_id`를 사용합니다. 이메일 확인 여부와 독립적으로 카카오·LINE 계정을 사용할 수 있습니다.

1. Supabase Authentication에서 Manual identity linking을 활성화합니다.
2. URL Configuration의 Redirect URLs에 `https://www.amenmoa.com/`, 개발 주소 `https://amenmoa-dev.duckdns.org/`, 모바일 주소 `com.amenmoa.app://auth/callback`을 등록합니다.
3. Kakao Login, Google OAuth 웹 클라이언트, Apple Sign in with Apple Services ID, LINE Login 채널에 Supabase 콜백 `https://ekbrttaugdjbbwowtigp.supabase.co/auth/v1/callback`을 등록합니다.
4. Supabase의 Kakao, Google, Apple 제공자를 활성화하고 각 콘솔의 클라이언트 ID와 시크릿을 입력합니다. 카카오는 REST API 키를 사용하고 이메일 없이 가입을 허용합니다. Apple은 Services ID와 해당 ID용 서명된 client secret을 사용하며 만료 전에 교체합니다.
5. LINE은 사용자 지정 OIDC 제공자로 등록합니다. 식별자 `custom:line`, issuer `https://access.line.me`, 채널 ID와 채널 시크릿, 범위 `openid profile`을 사용하고 이메일 없이 가입을 허용합니다.
6. 기존 이메일 계정으로 프로필에서 소셜 계정을 연결한 뒤 로그아웃하고 해당 소셜 버튼으로 접속해 같은 기도 기록이 보이는지 확인합니다. 다른 회원에 이미 연결된 소셜 계정은 수동으로 병합하지 않습니다.
