# 컴퍼니 디펜스 공식 홈페이지

이 폴더에는 정적 페이지를 만드는 HTML 조각과 스타일을 둔다. 게임과 웹 모두 [정책 원문](../../assets/data/policies.json)을 읽는다. 문서를 개정할 때는 버전과 동의 화면을 함께 확인한다. 운영자와 이메일을 변경할 때는 문서 본문과 게임의 고객지원 창도 확인한다.

## 미리보기

저장소 루트에서 다음 명령으로 홈페이지와 문서만 생성할 수 있다.

```powershell
python tools/package_web.py --site-only build/website-preview
python -m http.server 8080 --directory build/website-preview --bind 127.0.0.1
```

[로컬 홈페이지](http://127.0.0.1:8080/site/)에서 문서를 확인한다. 웹 배포는 안내문과 공식 홈페이지를 공개하고 게임은 암호화한 초대 테스트로만 제공한다. 원본 게임 빌드 경로는 게시하지 않는다.

## 공개 전에 확인할 항목

- 웹 버전의 [공식 홈](https://chw3021.github.io/CompanyDefense/site/), [개인정보처리방침](https://chw3021.github.io/CompanyDefense/site/privacy.html), [계정 삭제](https://chw3021.github.io/CompanyDefense/site/delete.html), [고객지원](https://chw3021.github.io/CompanyDefense/site/support.html) 주소를 로그아웃한 브라우저에서 열어 본다.
- 계정 삭제 안내에서 이메일 작성 링크가 열리는지 확인한다. 문의를 접수한 뒤 소유자를 확인하고 처리한다.
- 운영자가 이메일 요청을 받을 수 있는지, 본인 확인과 문의 기록 파기 절차를 지킬 수 있는지 확인한다. 실제 처리 항목, 국외 이전, 보관 기간과 시행 시점을 검토한다. 실제 광고나 결제 기능을 추가하면 약관, 방침, 환불 안내, 고객지원 문구를 함께 검토한다.

참고 자료는 [Google Play 계정 삭제 안내](https://support.google.com/googleplay/android-developer/answer/13327111?hl=ko), [Firebase 개인정보 및 보관 기간](https://firebase.google.com/support/privacy?hl=ko), [Realtime Database 위치](https://firebase.google.com/docs/database/locations?hl=ko), [GitHub Pages 접속 기록 안내](https://docs.github.com/en/pages/getting-started-with-github-pages/what-is-github-pages)에서 확인할 수 있다.
