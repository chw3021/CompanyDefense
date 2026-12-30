# Android Google 계정 연동

안드로이드에서 Google 연동과 계정 삭제 본인 확인에 쓰는 선택형 플러그인이다. 플랫폼별 설정을 마치기 전에도 게스트로 플레이할 수 있다. 이 플러그인은 iOS와 웹에 포함되지 않는다.

## 계정 설정

1. 기존 게임과 같은 Firebase 프로젝트에서 Google 로그인을 사용하도록 설정한다. Android 앱의 패키지명은 현재 `io.github.chw3021.companydefense`다. 실제 내보내기 설정과 일치해야 한다.
2. 실제로 설치될 앱의 서명 인증서 SHA-1을 Firebase에 등록한다. 로컬 디버그, 직접 서명한 APK, Google Play 배포본의 인증서가 다를 수 있다. Play 앱 서명을 쓰면 Play Console의 앱 서명 키 인증서도 확인한다. 각 패키지명과 SHA-1 조합의 Android OAuth 클라이언트가 같은 프로젝트에 있는지 확인한다.
3. 같은 프로젝트의 **웹 애플리케이션 OAuth 클라이언트 ID**를 `scripts/autoload/account_keys.gd`의 `WEB_CLIENT_ID`에 설정한다. 파일이 없다면 `account_keys.example.gd`를 참고한다. 모바일용 파일에서 `DEVICE_CLIENT_ID`와 `DEVICE_CLIENT_SECRET`은 빈 문자열로 둔다. OAuth 비밀번호, 서비스 계정 키, 로그인 토큰을 포함하거나 커밋하지 않는다.
4. OAuth 동의 화면이 테스트 상태라면 테스트할 Google 계정을 등록한다. 이 구현은 Google ID 토큰을 게임의 기존 Firebase Auth REST 처리기로 넘긴다. Android용 Firebase SDK나 `google-services.json`을 플러그인에 넣을 필요가 없다.

[Firebase Android Google 로그인 설정](https://firebase.google.com/docs/auth/android/google-signin)과 [서명 인증서 확인 절차](https://developers.google.com/android/guides/client-auth)를 참고한다.

## 플러그인 빌드와 적용

[Godot 4.7.2의 Android 설정](https://github.com/godotengine/godot/blob/4.7.2-stable/platform/android/java/app/config.gradle)에 맞춰 JDK 17, Android SDK Platform 36, Android SDK Build Tools, Gradle 8.11.1과 Android Gradle Plugin 8.6.1을 사용한다. `JAVA_HOME`과 `ANDROID_HOME`을 설정한다. 필수 라이브러리의 버전은 [maven.txt](../native/google_sign_in/addon/maven.txt)에 있다. 처음 빌드할 때 Google Maven과 Maven Central에 접근할 수 있어야 한다.

1. Godot 4.7.2의 내보내기 템플릿과 Android Gradle 빌드 템플릿을 설치한다. 프로젝트의 `android/build/gradlew.bat`을 사용할 수 있다.
2. 저장소 루트에서 아래 명령을 실행한다. 이미 같은 이름의 플러그인을 변경했다면 먼저 변경 사항을 보관한다.

```powershell
.\android\build\gradlew.bat -p native/google_sign_in stagePlugin
if ($LASTEXITCODE -ne 0) { throw "플러그인 빌드 실패" }
New-Item -ItemType Directory -Force -Path addons/company_google | Out-Null
Copy-Item -Path native/google_sign_in/build/addons/company_google/* -Destination addons/company_google -Force
```

3. `addons/company_google`에 `plugin.cfg`, `plugin.gd`, `maven.txt`, `company-google-debug.aar`, `company-google-release.aar`가 모두 있는지 확인한다. 원본 `native/google_sign_in`에는 Godot가 빌드 소스를 가져오지 않도록 `.gdignore`가 있다. 원본 폴더 전체를 복사하면 플러그인을 인식하지 못한다.
4. Godot의 프로젝트 설정에서 **플러그인 → CompanyGoogle**을 활성화한다. 대상 Android 프리셋에서 Gradle 빌드를 켜고 최소 API 24 이상, 인터넷 권한을 확인한다. 현재 `Android-Store`는 Gradle을 사용한다. `Android`와 `Android-Emulator`는 Gradle이 꺼져 있어 해당 프리셋에서 로그인까지 테스트하려면 Gradle 빌드를 켜야 한다.
5. 다른 개발 PC와 CI에서도 활성화된 프로젝트를 열기 전에 같은 플러그인 파일을 준비한다. 원본을 수정한 경우 빌드와 복사를 반복한다.

## 호출 규약

- `Engine.has_singleton("CompanyGoogle")` 확인 후 `Engine.get_singleton("CompanyGoogle")`로 가져온다. 사용자가 연동 또는 본인 확인을 선택한 시점에만 `signIn(webClientId: String)`을 호출한다.
- `sign_in_finished(id_token: String, error: String)` 신호는 비동기다. 성공하면 ID 토큰과 빈 오류 문자열을 보낸다. 취소, 실패, 120초 초과 시 빈 토큰과 안내 문구를 보낸다. 동시 요청은 하나로 처리하므로 응답 전까지 추가 요청을 막는다.
- ID 토큰은 Firebase 인증 요청에만 사용한다. 로그, 분석 이벤트, 저장본, 클립보드에 복사하지 않는다. 계정 삭제는 인증 결과의 계정과 기존 계정을 대조한 뒤 별도 확인을 거쳐 서버에서 처리한다.
- 연동 해제 후 `clearCredentialState()`로 기기의 자격 증명 제공자에 로그아웃을 알린다. 이 호출은 서버 계정과 클라우드 기록을 삭제하지 않는다.

## 기기 확인

- Google Play 서비스가 있는 기기에서 최초 연동, 계정 선택 취소, 네트워크 실패 뒤 재시도, 백그라운드 전환과 복귀를 확인한다.
- 두 개의 테스트 계정으로 연동 해제 후 계정 변경, 저장본 선택, 삭제 시 다른 계정의 재인증 거부를 확인한다. 삭제 테스트는 삭제해도 되는 별도 계정과 데이터로 진행한다.
- 앱에서 Play 배포본의 로그인도 확인한다. 인증서가 다르면 로컬 APK에서만 성공할 수 있다.
- 플러그인이 없는 빌드에서는 게스트 플레이가 유지되고 로그인 설정 안내가 표시되는지 확인한다.

구현은 [Android Credential Manager의 Google 로그인 버튼 흐름](https://developer.android.com/identity/sign-in/credential-manager-siwg-implementation)과 [Godot Android 플러그인 v2](https://docs.godotengine.org/en/stable/tutorials/platform/android/android_plugin.html)를 따른다.
