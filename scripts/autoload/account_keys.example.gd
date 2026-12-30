# 구글 계정 연동용 OAuth 클라이언트 값 예시. 같은 폴더에 account_keys.gd 로 복사해 값을 채운다 (커밋하지 않음).
# 값은 Google Cloud 콘솔 > company-defense > API 및 서비스 > 사용자 인증 정보에 있다.
# 웹 배포는 GitHub Actions가 WEB_CLIENT_ID로 이 파일을 만든다. 모바일 배포용 파일에도 기기 코드 값은 넣지 않는다.
extends RefCounted

const WEB_CLIENT_ID := ""         # 웹 로그인 및 Android, iOS의 Google ID 토큰 대상
const DEVICE_CLIENT_ID := ""      # TV 및 입력 제한 기기 클라이언트 ID
const DEVICE_CLIENT_SECRET := ""  # 위 클라이언트의 보안 비밀번호
