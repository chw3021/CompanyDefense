# 컴퍼니 디펜스 계정 탈퇴 서버

앱과 웹에서 같은 `deleteAccount` 함수를 호출한다. 게임 파일을 배포해도 이 함수와 Realtime Database 규칙은 자동으로 반영되지 않는다. 테스트용 프로젝트에서 먼저 검증하고, 운영 배포 전에는 실제 데이터베이스의 기존 규칙과 이 저장소의 규칙을 비교한다.

## 요청과 처리 순서

1. `us-central1`의 HTTPS 함수에 `POST`로 `{"confirm":true}`만 보낸다. 헤더는 `Content-Type: application/json`, `Authorization: Bearer <Firebase ID token>`이다. UID나 토큰을 URL에 넣지 않는다. 브라우저의 CORS 사전 요청을 허용하며 실제 처리에는 유효한 토큰이 필요하다.
2. 서버는 `verifyIdToken(token, true)`로 폐기 여부를 확인하고 토큰의 UID만 사용한다. Google 계정은 인증 시각(`auth_time`) 기준 5분 이내여야 한다. 이전 버전에서 발급한 익명 계정은 새로 갱신한 토큰의 발급 시각(`iat`) 기준 5분 이내이며 현재도 연결된 인증 제공자가 없어야 한다. [토큰 검증 및 세션 관리](https://firebase.google.com/docs/auth/admin/manage-sessions)와 [토큰 필드](https://firebase.google.com/docs/reference/admin/node/firebase-admin.auth.decodedidtoken)에 따른다.
3. `_deletionLocks/<uid>`에 만료 시각을 기록한다. DB 규칙이 해당 UID의 기존 세션 및 다른 익명 계정의 해당 UID로의 닉네임 이전을 차단한다. 관리자만 잠금 정보를 읽고 쓸 수 있다.
4. `names`는 [값 인덱스](https://firebase.google.com/docs/database/security/indexing-data)로 소유 항목을 찾고 각 항목의 현재 소유자가 그대로인 경우에만 트랜잭션으로 삭제한다. 주간 순위는 [shallow 조회](https://firebase.google.com/docs/database/rest/retrieve-data)로 주차 키만 가져온다. `saves/<uid>`, `leaderboards/endless/<uid>`, 모든 `leaderboards/weekly/w숫자/<uid>`를 한 번에 지운다.
5. DB 정리 후 [Firebase Auth 사용자 삭제](https://firebase.google.com/docs/auth/admin/manage-users)가 성공한 경우에만 HTTP 200과 `{"deleted":true}`를 반환한다. 이때 클라이언트는 요청한 범위에 따라 기기 기록을 정리한다. Firebase 계정을 삭제해도 Google 계정은 유지된다.

인증 오류는 401 또는 403, 요청 형식 오류는 400 또는 405, 삭제 결과를 확인하지 못한 경우는 503이다. 오류가 발생하면 기기 기록은 유지한다. 닉네임이나 순위 등 일부 서버 기록은 이미 삭제됐을 수 있다. 인증 계정이 남아 있으면 다시 인증하고 탈퇴를 재시도할 수 있다. 응답이 유실되어 재인증할 수 없으면 고객지원에서 처리 결과를 확인한다. 토큰이나 서비스 계정 키를 문의 내용, 로그 또는 저장소에 남기지 않는다.

잠금 기간은 요청 처리 시작 시점부터 65분이다. 기존 ID 토큰의 유효 기간과 처리 여유를 고려했다. `purgeDeletionLocks`가 매시간 만료된 잠금을 최대 1,000건씩 지운다. 처리 도중 실패한 요청도 같은 정리 대상이다. 통상 65~125분 뒤에 제거되며 정리 작업이 지연되면 그동안 동기화가 제한된다. 재시도하면 잠금 시각도 갱신된다.

## 로컬 검증

Node.js 22와 npm을 사용한다. 아래 명령은 저장소 루트의 PowerShell에서 실행한다. 단위 테스트는 인증과 DB 대역을 사용한다.

```powershell
Push-Location -LiteralPath .\functions
npm.cmd ci --ignore-scripts
npm.cmd test
Pop-Location
```

Firebase CLI와 Java가 있으면 [Realtime Database 에뮬레이터](https://firebase.google.com/docs/emulator-suite/connect_rtdb)에서도 규칙 및 삭제 경로를 검사할 수 있다. 테스트 전용 `demo-company-defense`의 빈 에뮬레이터를 사용한다. 에뮬레이터 주소는 반드시 `127.0.0.1`이어야 한다.

```powershell
firebase.cmd emulators:exec --only database --project demo-company-defense "node functions/test/emulator.js"
```

타인의 저장본 접근, 잠금 삭제, 탈퇴 후 재등록 시도에는 의도적으로 `permission_denied`가 발생한다. 끝에 `RTDB emulator: PASS`가 표시되는지 확인한다. 이 테스트에서는 인증 정보와 사용자 삭제를 대역으로 처리하므로 실제 로그인과 클라우드 실행 권한은 별도로 검증한다.

## 배포 준비와 순서

- Firebase의 [Blaze 요금제](https://firebase.google.com/docs/functions/get-started), [Node.js 22 런타임](https://firebase.google.com/docs/functions/manage-functions), Cloud Scheduler API를 준비한다. [예약 함수 비용 안내](https://firebase.google.com/docs/functions/schedule-functions)에 따르면 Cloud Scheduler 작업은 Google 계정당 3개까지 무료이며 초과 작업은 개당 월 0.10달러다. 함수 실행과 DB, 네트워크 사용량 등에 따라 별도 비용이 발생할 수 있다.
- 앱의 Firebase 프로젝트와 기본 RTDB 인스턴스가 일치하는지 확인한다. 실행 서비스 계정에 필요한 [Firebase 권한](https://firebase.google.com/docs/projects/iam/roles-predefined-product)을 부여한다. 삭제 함수에는 Auth 사용자 조회·삭제와 RTDB 읽기·쓰기가 필요하고, 예약 함수에는 RTDB 읽기·쓰기가 필요하다. 런타임의 기본 인증 정보를 사용하며 [REST 조회 시 액세스 토큰은 헤더](https://firebase.google.com/docs/database/rest/auth)로 보낸다.
- [Firebase CLI 배포](https://firebase.google.com/docs/cli)는 기존 콘솔 규칙을 덮어쓴다. `database.rules.json`과 콘솔 복사용 `database.rules.console.json`은 같은 내용으로 유지한다. 먼저 함수 세 개를 반영하고, 순위 직접 쓰기를 차단하는 규칙과 새 클라이언트를 함께 전환한다. 구버전 클라이언트의 순위 등록은 이 규칙에서 거절된다. 테스트 프로젝트의 에뮬레이터와 실제 연동 환경에서 별도로 검증한다.

```powershell
$projectId = "<배포할 Firebase 프로젝트 ID>"
firebase.cmd deploy --project $projectId --only "functions:deleteAccount,functions:purgeDeletionLocks,functions:submitRank"
firebase.cmd deploy --project $projectId --only database
```

배포 결과의 `deleteAccount` HTTPS 주소를 게임의 `Account.DELETE_URL`과 대조한다. 외부에서 호출할 수 있는 함수는 삭제 요청용 HTTPS 함수다. 예약 정리는 Cloud Scheduler로만 실행한다. 테스트 계정의 재인증, 닉네임 양도, 복수 주차 순위 삭제, 타인 기록 보존, 잠금 자동 정리를 확인한 후 실제 서비스에 연결한다.
