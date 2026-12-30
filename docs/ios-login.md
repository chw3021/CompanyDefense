# iOS 계정 연동 준비

현재 저장소에는 Godot 4.7.2용 [Objective-C++ 연결 코드](../native/ios_google/CompanyGoogle.mm)와 [플러그인 설정](../native/ios_google/CompanyGoogle.gdip)이 있다. Mac에서 컴파일, 서명, 기기 로그인을 확인하기 전 단계다. `native/ios_google/.gdignore`로 미완성 플러그인을 게임에서 제외했다. 바이너리가 없는 iOS 빌드는 게스트로 플레이할 수 있다.

## Mac에서 준비할 항목

1. 현재 iOS 내보내기 프리셋의 Bundle ID는 `io.github.chw3021.companydefense`다. Apple Developer에서 사용할 수 있는지 확인하고 Team ID와 서명 설정을 채운다. 변경한다면 Xcode와 Google의 iOS 클라이언트에도 같은 Bundle ID를 사용한다.
2. 게임이 사용하는 Firebase 프로젝트에서 Google 인증을 활성화하고, 같은 Google Cloud 프로젝트에 iOS용 OAuth 클라이언트를 만든다. 웹 앱용 클라이언트 ID는 기존 Firebase 로그인에 사용하는 것과 일치시킨다. [Google의 iOS 클라이언트 설정 안내](https://developers.google.com/identity/sign-in/ios/start-integrating)
3. [키 파일 예시](../scripts/autoload/account_keys.example.gd)를 같은 폴더의 `account_keys.gd`로 복사한다. 모바일 빌드에는 `WEB_CLIENT_ID`만 채우고 나머지 두 값은 빈 문자열로 둔다. 실제 파일, 토큰, 인증서는 저장소에 올리지 않는다.
4. 앱의 최종 Info.plist에 아래 값을 넣는다. 기존 URL 유형은 보존한다. [Google ID 토큰 안내](https://developers.google.com/identity/sign-in/ios/backend-auth)

| Info.plist 키 | 값 |
| --- | --- |
| `GIDClientID` | iOS OAuth 클라이언트 ID |
| `GIDServerClientID` | `WEB_CLIENT_ID`와 같은 웹 앱용 ID |
| `CFBundleURLTypes` 배열의 `CFBundleURLSchemes` | iOS 클라이언트 ID를 점 단위로 역순 정렬한 URL 스킴. Google 콘솔의 iOS URL 스킴 값을 복사한다. |

## 플러그인 빌드와 연결

1. Godot와 내보내기 템플릿의 버전을 맞춘다. 동일한 태그의 엔진 소스에서 SCons로 iOS 헤더를 생성한다. 공식 플러그인 설명에는 4.7 반영이 덜 된 부분이 있으므로 실제 템플릿의 컴파일 설정을 따른다. [iOS 엔진 빌드](https://docs.godotengine.org/en/4.7/engine_details/development/compiling/compiling_for_ios.html)와 [iOS 플러그인 제작](https://docs.godotengine.org/en/4.7/tutorials/platform/ios/ios_plugin.html)
2. Xcode 정적 라이브러리 타깃에 `CompanyGoogle.mm`을 넣고 Objective-C ARC와 모듈을 켠다. 헤더 검색 경로에 엔진 소스 루트를 추가한다. C++ 표준, 전처리 매크로, 최소 iOS 버전과 대상 아키텍처는 해당 디버그 또는 릴리스 템플릿에 맞춘다.
3. Swift Package Manager에서 [GoogleSignIn-iOS](https://github.com/google/GoogleSignIn-iOS)의 `GoogleSignIn` 제품을 추가한다. 플러그인 컴파일과 최종 앱 링크에서 동일 버전을 사용한다. Xcode에서 패키지가 처리하는 라이브러리와 리소스를 수동으로 중복 복사하지 않는다.
4. iPhone용과 시뮬레이터용 정적 라이브러리를 각각 빌드한다. 두 제품의 파일명과 경로를 맞춘 다음 아래 예시처럼 묶는다. 릴리스는 출력명에도 `release`를 넣고 동일하게 생성한다.

   ```sh
   xcodebuild -create-xcframework \
     -library Debug-iphoneos/libCompanyGoogle.a \
     -library Debug-iphonesimulator/libCompanyGoogle.a \
     -output CompanyGoogle.debug.xcframework
   ```

5. `ios/plugins/CompanyGoogle/`에 `CompanyGoogle.gdip`, `CompanyGoogle.debug.xcframework`, `CompanyGoogle.release.xcframework`를 넣는다. `.gdignore`는 복사하지 않는다. Godot의 iOS 내보내기 옵션에서 플러그인을 켜고 Xcode 프로젝트를 생성한다.
6. 생성된 앱 타깃에 GoogleSignIn 패키지, 서명, Info.plist 키와 `-ObjC` 링크 플래그가 반영됐는지 다시 확인한다. 프로젝트를 다시 내보낼 때 Xcode에서 수동으로 추가한 값이 유지되는지 확인한다.

## 로그인과 실기기 점검

[Godot 앱 델리게이트](https://github.com/godotengine/godot/blob/4.7.2-stable/drivers/apple_embedded/godot_app_delegate.mm)에 서비스를 추가해 앱과 장면의 URL 콜백을 모두 [Google SDK](https://developers.google.com/identity/sign-in/ios/sign-in)에 전달한다. `CompanyGoogle.signIn(web_client_id)` 호출 결과는 `sign_in_finished(id_token, error)`로 받는다. Google ID 토큰을 [Account](../scripts/autoload/account.gd)에 넘기고 SDK의 로그인 상태는 해제한다. 이후 Firebase가 게임 세션을 관리한다.

- [ ] 서명한 iPhone에서 싱글턴과 신호가 인식되고, 로그인 성공·취소·네트워크 오류 후 대기창이 닫힌다. 토큰은 로그에 출력하지 않는다.
- [ ] 다른 앱에 다녀온 뒤 로그인 화면으로 복귀하고, 연동을 해제한 뒤 다른 계정을 선택할 수 있다.
- [ ] 동일한 테스트 계정으로 Android와 iOS 간 저장본 선택 및 복구를 확인한다. 새 기기에서 클라우드 기록을 덮어쓰지 않는지 확인한다.
- [ ] 삭제 전 같은 계정으로 다시 인증하고 취소, 다른 계정 선택, 정상 삭제, 재로그인 시나리오를 별도 테스트 계정으로 검증한다.

## App Store 심사 전 검토

Google로 기본 게임 계정을 만들거나 인증한다면 [Apple 심사 지침 4.8](https://developer.apple.com/app-store/review/guidelines/#login-services)의 예외가 적용되는지 확인한다. 예외가 없으면 이름·이메일로 수집을 제한하고 이메일을 숨길 수 있으며 동의 없이 광고용 행동 정보를 수집하지 않는 동등한 로그인 선택지가 필요하다. 이 게임은 클라우드 저장과 순위를 계정에 연결하므로 Sign in with Apple을 우선 검토한다. 게스트 플레이만으로 요건을 충족한다고 가정하지 않는다.

Apple 로그인은 별도 구현이 필요하다. 도입 시 기존 Google 사용자의 기록을 유지하는 계정 연결, 비공개 이메일, 재인증과 [앱 내 계정 삭제](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion)까지 함께 검증한다.
