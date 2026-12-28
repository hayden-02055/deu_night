# SDD — Phase 2: Railway 배포 전환

```yaml
artifact:
  type: sdd
  version: 1
  task: phase2-railway-deploy
  date: 2026-12-29

based_on:
  roadmap: 없음 (roadmap.md, PROGRESS.md가 없는 단발 이벤트 프로젝트)
  reference:
    - docs/SDD/sdd-phase1-mascot-hero.v1.md
  implementation:
    - site/index.html
    - schema.sql
    - tests/mascot.spec.mjs      # Phase 1 산출물
    - package.json               # Phase 1 산출물

decisions_carried_in:
  - Phase 1 구현이 끝났고 완료 판정을 모두 통과했다고 가정한다
  - 배포처는 Railway다
  - 방명록과 인원 데이터는 Supabase에 그대로 둔다
  - 정적 페이지 1개 구성을 유지하고, 프레임워크와 번들러를 쓰지 않는다
```

## 1. 목적

**이 단계가 끝나면 `railway up` 한 번으로 페이지가 배포되고, Supabase 설정은 코드가 아니라 Railway 변수에서 들어온다.**

```
폰 브라우저 ─ 페이지, 이미지, /config.js ─→ Railway (Caddy)
     └────── 방명록 읽기와 쓰기 (RPC) ─────→ Supabase
```

Railway는 정적 파일만 내보낸다. 12–18초마다 오는 방명록 요청은 Supabase로 바로 간다.

## 2. 범위

| 포함 | 포함하지 않음 |
|---|---|
| `Dockerfile`, `Caddyfile`, `start.sh` 추가 | DB를 Railway Postgres로 이전 |
| 하드코딩된 Supabase 설정을 `/config.js`로 분리 | `schema.sql`과 RPC 변경 |
| `/healthz` 추가 | 화면 디자인과 기능 변경 |
| 스모크 테스트 `scripts/smoke.sh` | `index.html`의 CSS, JS 파일 분리 |
| Phase 1 테스트의 설정 주입 방식 수정 | GitHub 자동 배포, 커스텀 도메인 |

실행 세션은 `railway` 명령을 실행하지 않는다. 배포는 사용자가 10절대로 한다.

## 3. 선행 Phase 보정

### C1. "`site/` 폴더를 그대로 올리는 방식" (Phase 1 비변경 조건 4)

배포 단위를 `site/` 폴더에서 Docker 이미지로 바꾼다. 브라우저용 라이브러리와 번들러를 추가하지 않는다는 조건은 유지한다.

### C2. 테스트의 미리보기 모드 강제 (Phase 1 8절)

HTML의 두 상수를 빈 문자열로 바꾸던 방식을 없앤다. 대신 `config.js` 요청을 가로채 `window.NIGHT_CONFIG={"url":"","key":""};`로 응답한다. T1–T8의 검증 내용은 바꾸지 않는다.

### C3. Phase 번호

Phase 1의 미결 사항 "Phase 2 (행사 종료 후 정리)"는 **Phase 3**으로 옮긴다.

## 4. 설계 판단

| 라벨 | 결정 | 버린 대안과 사유 |
|---|---|---|
| ⭐ A | Dockerfile로 빌드한다 | Railpack 자동 감지는 테스트용 `package.json` 때문에 Node 앱으로 판단할 수 있다 |
| ⭐ B | `railway.json`과 `railway.toml`을 만들지 않는다 | Railway 문서상 폐기 예정이고 새 서비스에는 적용할 수 없다 |
| ⭐ C | 설정이 없거나 틀리면 서버가 시작하지 않는다 | 설정 없이 뜨면 미리보기 모드가 되어, 사람들이 남긴 글이 저장되지 않고 사라진다 |
| D | 웹 서버는 Caddy다 | 환경 변수 주입, 압축, 헤더를 설정 파일 1개로 끝낸다 |
| E | DB는 Supabase에 둔다 | 옮기면 API 서버를 새로 만들어야 하고, 1커밋 범위를 넘는다 |
| F | `sb_publishable_` 키만 받는다 | 예전 JWT 키는 anon과 service_role의 겉모양이 같아 실수를 막기 어렵다 |

## 5. 파일 배치

```
Dockerfile            신규
Caddyfile             신규
start.sh              신규
.dockerignore         신규
scripts/smoke.sh      신규
site/index.html       수정: 설정 읽는 부분만
tests/mascot.spec.mjs 수정: C2만
```

## 6. 설정 주입

### 환경 변수

| 이름 | 형식 (값 전체가 일치해야 한다) | 넣는 곳 |
|---|---|---|
| `SUPABASE_URL` | `https://<소문자·숫자·하이픈>.supabase.co`, 끝에 `/` 없음 | Railway 변수 |
| `SUPABASE_KEY` | `sb_publishable_` 뒤에 영문, 숫자, `_`, `-` | Railway 변수 |
| `PORT` | 숫자. 없으면 8080 | Railway가 자동 주입 |

### `/config.js` 응답

```js
window.NIGHT_CONFIG={"url":"<SUPABASE_URL>","key":"<SUPABASE_KEY>"};
```

### `site/index.html`

- 설정 스크립트보다 먼저 `<script src="config.js"></script>`를 불러온다. `async`와 `defer`는 쓰지 않는다.
- `SUPABASE_URL`과 `SUPABASE_KEY`는 `window.NIGHT_CONFIG`의 `url`과 `key`에서 읽고, 없으면 빈 문자열로 둔다.
- 값을 직접 채우라는 기존 주석은 지운다.
- 파일을 로컬에서 바로 열면 지금처럼 미리보기 모드로 돈다.

## 7. 서버

### `start.sh`

- 두 변수를 검사한다. 틀리면 표준 오류에 `CONFIG_ERROR: <변수 이름>`을 쓰고 종료 코드 1로 끝낸다. **값은 출력하지 않는다.**
- 줄바꿈이 든 값도 거부한다. `grep`은 줄 단위로 검사하므로 `grep`만으로는 걸러지지 않는다.
- 검사를 통과하면 `exec`로 Caddy를 실행한다.

### `Caddyfile`

| 경로 | 응답 | Cache-Control |
|---|---|---|
| `/healthz` | 200, 본문 `ok` | `no-cache` |
| `/config.js` | 6절의 응답, `text/javascript` | `no-store` |
| `/mascot.png` | 파일, 없으면 404 | `public, max-age=3600` |
| 그 외 | `/srv`의 정적 파일, 없으면 404 | `no-cache` |

- 전역 옵션: `admin off`, `auto_https off`
- 주소는 `:{$PORT}`. 호스트 이름으로 요청을 거르지 않는다.
- 공통: gzip 압축, `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`
- 디렉터리 목록을 켜지 않는다.

### `Dockerfile`

- 기반 이미지: `caddy:2-alpine`
- 복사하는 것: `site/` → `/srv`, `Caddyfile` → `/etc/caddy/Caddyfile`, `start.sh`
- 시작 명령: `start.sh`

`.dockerignore`는 전부 제외한 뒤 `site/`, `Caddyfile`, `start.sh`만 허용한다.

> 확인된 사실: 이 라우팅, 헤더, 변수 검사는 Caddy 2.10.2에서 시제품으로 실행해 동작을 확인했다. Docker 이미지 빌드와 줄바꿈 검사는 확인하지 않았다.

## 8. 기술적 비변경 조건

| # | 조건 | 사유 |
|---|---|---|
| 1 | `schema.sql`, RPC 이름, 인자, 호출 주기를 바꾸지 않는다 | 운영 중인 DB와 어긋난다 |
| 2 | 포트를 고정하지 않는다 | Railway가 주입한 `PORT`를 듣지 않으면 헬스체크가 실패한다 |
| 3 | 설정 검사를 경고로 낮추지 않는다 | 결정 C. 글이 조용히 사라지는 사고를 막는 유일한 장치다 |
| 4 | secret 키와 운영 암호를 Railway 변수에 넣지 않는다 | `/config.js`는 누구나 볼 수 있고, 서버에는 필요 없는 값이다 |
| 5 | 이미지에 `schema.sql`, `docs/`, `tests/`를 넣지 않는다 | 내부 파일이 공개될 경로를 없앤다 |
| 6 | 방명록 요청을 Railway로 중계하지 않는다 | 요청량이 배로 늘고 장애 지점이 하나 더 생긴다 |
| 7 | Phase 1 비변경 조건 1, 2, 3, 5, 6, 7, 8, 9를 유지한다 | 이번 단계와 무관하며 사유가 그대로 유효하다 |

## 9. 테스트 전략

`scripts/smoke.sh <기준 URL>`은 S1–S5를 검사하고, 하나라도 실패하면 0이 아닌 코드로 끝난다. 로컬 컨테이너와 실제 배포 주소에 같은 스크립트를 쓴다.

`npm run test:container`는 `night` 이미지를 가짜 값(`https://abc.supabase.co`, `sb_publishable_test`)으로 띄워 S1–S5를 돌리고, 이어서 S6–S7을 검사한다. 끝나면 띄운 컨테이너를 지운다. 실제 Supabase에는 요청하지 않는다.

| ID | 검증 |
|---|---|
| T1–T8 | Phase 1 테스트 그대로 통과 |
| S1 | `/healthz`가 200과 `ok`를 준다 |
| S2 | `/`가 200이고 "우리 여기서"가 들어 있다 |
| S3 | `/config.js`가 `no-store`이고, `url`과 `key`가 6절 형식과 맞는다 |
| S4 | `/Caddyfile`, `/start.sh`, `/schema.sql`, `/docs/`가 모두 404다 |
| S5 | `/`에 gzip 압축과 `nosniff` 헤더가 있다 |
| S6 | 변수 없음, `sb_secret_x`, 끝에 `/`가 붙은 URL, 따옴표가 든 URL, 줄바꿈이 든 URL에서 각각 종료 코드 1이고, 출력에 `CONFIG_ERROR`가 있다 |
| S7 | `PORT=9123`으로 띄우면 9123 포트에서 S1이 통과한다 |

## 10. 배포 절차 (사용자)

1. `npm i -g @railway/cli` 후 `railway login`
2. `railway init`으로 프로젝트를 만들고 `railway add`로 빈 서비스를 추가
3. `railway variable set SUPABASE_URL=...` 과 `railway variable set SUPABASE_KEY=sb_publishable_...`
4. 대시보드의 서비스 설정에서 헬스체크 경로를 `/healthz`로 지정하고, Serverless(유휴 시 잠들기)를 끈다
5. `railway up`
6. `railway domain`으로 공개 주소 생성
7. `sh scripts/smoke.sh https://<생성된 주소>`
8. 폰으로 접속해 노란 미리보기 띠가 없는지 보고, 글 1개를 남긴 뒤 새로고침해도 남는지 확인

문제가 생기면 `railway logs`에서 `CONFIG_ERROR`를 먼저 찾는다.

## 11. 완료 판정

착수 전에 Phase 1 완료 커밋에 `git tag phase1-done`을 붙인다. Docker가 실행 중이어야 한다.

- [ ] `npx playwright test` 종료 코드 0
- [ ] `docker build -t night .` 종료 코드 0
- [ ] `npm run test:container` 종료 코드 0, S1–S7 통과
- [ ] `git diff --exit-code phase1-done -- schema.sql` 종료 코드 0
- [ ] `! grep -Eq "supabase\.co|sb_publishable_|sb_secret_" site/index.html` 종료 코드 0
- [ ] `test ! -e railway.json && test ! -e railway.toml` 종료 코드 0

실제 배포 확인(10절 7–8번)은 Railway 계정이 필요해 구현 완료 판정에서 뺐다. 링크를 뿌리기 전 조건이다.

## 12. 미결 사항

| 항목 | 언제 | 비고 |
|---|---|---|
| 실제 배포 주소에서 스모크 테스트 | Phase 2 배포 직후 | 사용자 담당 |
| Supabase 동시 접속 한도 확인 | Phase 2 배포 직후 | Railway로 옮겨도 이 부하는 줄지 않는다 |
| 마스코트 사용 조건 확인 | Phase 2 배포 전 | Phase 1에서 이월 |
| `index.html`의 CSS, JS 분리 | Phase 3 | 배포 변경과 섞으면 문제 원인을 가리기 어렵다 |
| 방명록 보관 기간과 서비스 종료일 | Phase 3 | 총학과 협의. Railway 서비스도 함께 정리 |
