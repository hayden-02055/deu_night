# SDD — Phase 1: 제목 옆 마스코트 배치

```yaml
artifact:
  type: sdd
  version: 1
  task: phase1-mascot-hero
  date: 2026-12-29

based_on:
  roadmap: 없음 (roadmap.md, PROGRESS.md가 없는 단발 이벤트 프로젝트)
  reference: []
  implementation:
    - site/index.html
    - schema.sql

decisions_carried_in:
  - 별명 방명록과 시간대별 인원 그래프를 한 페이지에 둔다
  - 정적 HTML 1개와 Supabase RPC만 쓴다. 프레임워크와 빌드 단계는 없다
  - 로그인, 실명, 학번, 연락처, 안건 찬반 의견을 받지 않는다
  - 인원 그래프는 추억용이며 공식 정족수 집계가 아니다
  - 마스코트 이미지는 사용자가 직접 준비한다
```

## 1. 목적

**이 단계가 끝나면 제목 "우리 여기서 밤새웠다" 오른쪽 여백과 추억 카드의 같은 자리에 동의대 마스코트가 보이고, 이미지 파일이 없어도 페이지가 지금과 똑같이 동작한다.**

### 현재 상태 (기준 코드)

| 파일 | 역할 |
|---|---|
| `site/index.html` | 화면, 스타일, 스크립트 전부. 배포되는 폴더는 `site/`뿐이다 |
| `schema.sql` | 테이블 3개와 RPC. 읽기와 쓰기는 RPC로만 한다 |

브라우저가 호출하는 RPC는 4개다.

```sql
night_feed(after_id bigint) returns json
night_sign(nick text, msg text, client uuid) returns bigint
night_add_count(pass text, people int) returns void
night_hide(pass text, target bigint) returns void
```

`SUPABASE_URL`이나 `SUPABASE_KEY`가 비면 미리보기 모드로 돌고, 네트워크 없이 예시 글 3개를 보여준다. 테스트는 이 모드를 쓴다.

## 2. 범위

| 포함 | 포함하지 않음 |
|---|---|
| 제목 오른쪽 마스코트 슬롯 | 마스코트 그림 제작, 변형, 다운로드 |
| 추억 카드(canvas) 안의 마스코트 | 마스코트 애니메이션, 말풍선, 클릭 동작 |
| 이미지가 없을 때의 처리 | DB 스키마와 RPC 변경 |
| "학생들이 만든 페이지" 문구 | 방명록, 그래프, 운영 화면의 기능 변경 |
| Playwright 테스트 | 배포와 Supabase 프로젝트 생성 |

## 3. 설계 판단

| 라벨 | 결정 | 버린 대안과 사유 |
|---|---|---|
| ⭐ A | 제목과 마스코트를 2열 grid로 둔다 | `position:absolute`는 좁은 화면에서 제목을 덮는다 |
| ⭐ B | 정사각형 슬롯에 `object-fit: contain`으로 넣는다 | 원본 비율을 아직 모른다. `cover`는 귀나 발이 잘린다 |
| C | 파일이 없으면 슬롯을 숨긴다 | 깨진 이미지 아이콘이 첫 화면에 보인다 |
| D | 마스코트는 장식으로 보고 `alt=""`로 둔다 | 제목이 의미를 모두 전달한다 |

"이미지 옆 여백"은 **제목 오른쪽**으로 해석했다. 추억 카드에도 같은 여백이 있어 함께 적용한다.

## 4. 이미지 파일

| 항목 | 값 |
|---|---|
| 경로 | `site/mascot.png` (이름 고정) |
| 형식 | 배경이 투명한 PNG |
| 크기 | 긴 변 600px 이상 1200px 이하 |
| 용량 | 200KB(204,800바이트) 이하 |

실행 세션은 이 파일을 만들거나 내려받지 않는다. 파일이 없으면 구현과 테스트까지 끝내고, 사용자가 넣을 파일로 보고한다.

## 5. 화면 배치

### 마크업

기존 `<h1>`을 감싼다. 제목의 글자와 `<br>`은 그대로 둔다.

```html
<div class="hero">
  <h1>우리 여기서<br>밤새웠다</h1>
  <img id="mascot" src="mascot.png" alt="" width="600" height="600">
</div>
```

### 배치 규칙

- `.hero`: grid, 열 `minmax(0,1fr) auto`, `gap: 12px`, 아래 정렬, 아래 여백 14px
- `.hero h1`: `margin: 0`
- `#mascot`: `height: auto`, `aspect-ratio: 1`, `object-fit: contain`, `object-position: right bottom`

| 화면 너비 | 제목 글자 | 마스코트 너비 |
|---|---|---|
| 359px 이하 | 34px | 84px |
| 360–879px | `clamp(40px,11.5vw,76px)` | `clamp(84px,24vw,132px)` |
| 880–1199px | 56px | 120px |
| 1200px 이상 | 68px | 200px |

이 수치는 임시 이미지로 320–1280px의 12개 너비에서 확인했다. 손글씨 폰트와 대체 폰트 모두 제목이 2줄을 유지하고 겹치지 않았다.

### 이미지가 없을 때

`#mascot`의 로드가 실패하면 `hidden` 속성을 준다. 스크립트가 실행되기 전에 이미 실패한 경우(`complete && naturalWidth === 0`)도 같은 처리를 한다.

### 문구

그래프 아래 `.note`의 첫 줄을 다음으로 바꾼다. 둘째 줄의 출처 표기는 유지한다.

```
학생들이 만든 추억용 기록이에요. 공식 정족수 집계가 아니에요.
```

## 6. 추억 카드

카드는 1080×1350 canvas다. 제목은 x=70에서 시작하고 오른쪽 끝은 손글씨 폰트에서 약 649px, 대체 폰트에서 약 691px이다.

```js
// 원본 비율을 유지하고, 상자의 오른쪽 아래에 맞춘 그리기 좌표
function containBox(iw, ih, box) // → { x, y, w, h }

const CARD_MASCOT = { x: 706, y: 50, w: 300, h: 270 };
```

- 그리는 시점: 배경과 제목을 그린 뒤, 그래프를 그리기 전
- 그리는 조건: `naturalWidth > 0` 이고 `location.protocol`이 `http:` 또는 `https:`
- 조건이 거짓이면 마스코트 없이 카드를 만든다

## 7. 기술적 비변경 조건

| # | 조건 | 사유 |
|---|---|---|
| 1 | `schema.sql`을 수정하지 않는다 | 이미 배포된 DB와 어긋난다 |
| 2 | RPC 이름, 인자, 호출 주기(12–18초)를 바꾸지 않는다 | 같은 시간에 접속이 몰려도 요청량을 유지해야 한다 |
| 3 | 사용자 입력을 `innerHTML`로 넣지 않는다 | 누구나 쓰는 방명록이라 스크립트 삽입 위험이 있다 |
| 4 | 배포 코드에 라이브러리와 빌드 단계를 추가하지 않는다 | `site/` 폴더를 그대로 올리는 방식이 깨진다 |
| 5 | 마스코트를 외부 URL이나 base64로 넣지 않는다 | 외부 URL은 canvas 저장을 막고, base64는 HTML을 키운다 |
| 6 | 마스코트를 자르거나 늘이거나 색을 바꾸지 않는다 | 학교 상징물의 원형을 지켜야 한다 |
| 7 | "공식 정족수 집계가 아니에요" 문구를 지우지 않는다 | 마스코트가 붙으면 학교 공식 집계로 오해하기 쉽다 |
| 8 | 마스코트에 안건 찬반을 뜻하는 문구나 소품을 붙이지 않는다 | 학교의 입장으로 읽힌다 |
| 9 | secret 키, service_role 키, 운영 암호를 커밋하지 않는다 | 노출되면 방명록 전체를 조작할 수 있다. 암호를 넣은 SQL은 `schema.local.sql`에 둔다(`.gitignore` 등록됨) |

## 8. 테스트 전략

`@playwright/test`를 devDependency로 추가하고 `tests/mascot.spec.mjs`에 작성한다. `package.json`의 `test` 스크립트는 `playwright test`다. 테스트 서버는 `site/`를 `http://localhost`로 서빙한다.

실제 마스코트 파일에 의존하지 않는다. `mascot.png` 요청을 가로채 테스트용 이미지나 404로 응답한다. Supabase에는 요청을 보내지 않는다. 그래서 테스트가 읽는 HTML에서는 두 설정값을 빈 문자열로 바꿔 미리보기 모드를 강제한다.

| ID | 검증 |
|---|---|
| T1 | 너비 320, 359, 360, 390, 430, 768, 879, 880, 1024, 1199, 1200, 1280에서 제목 글자 영역과 `#mascot`이 겹치지 않는다 |
| T2 | T1의 모든 너비에서 제목이 2줄이고 가로 스크롤이 없다 |
| T3 | `mascot.png`가 404면 `#mascot`이 보이지 않고 페이지 오류가 0건이다 |
| T4 | `containBox`가 400×400, 300×900, 900×300 입력에서 비율을 유지하고 상자를 벗어나지 않는다 |
| T5 | 단색 테스트 이미지를 쓰면 추억 카드의 마스코트 상자 안에 그 색 픽셀이 있다 |
| T6 | 404일 때도 추억 카드가 1080×1350 PNG로 만들어진다 |
| T7 | `<img src=x onerror=...>`를 한마디로 남기면 글자 그대로 보이고 `#list` 안에 `img`가 생기지 않는다 |
| T8 | `.note`에 "학생들이 만든"과 "공식 정족수 집계가 아니에요"가 모두 있다 |

## 9. 완료 판정

착수 전에 기준 커밋을 만들고 `git tag base`를 붙인다.

- [ ] `npx playwright test` 종료 코드 0, T1–T8 통과
- [ ] `git diff --exit-code base -- schema.sql` 종료 코드 0
- [ ] `! grep -q "innerHTML" site/index.html` 종료 코드 0
- [ ] `! grep -Eq "sb_secret_|service_role[\"']" site/index.html` 종료 코드 0
- [ ] `! git ls-files --error-unmatch schema.local.sql` 종료 코드 0
- [ ] `test ! -f site/mascot.png || test $(wc -c < site/mascot.png) -le 204800` 종료 코드 0

## 10. 미결 사항

| 항목 | 언제 | 비고 |
|---|---|---|
| `site/mascot.png` 준비 | Phase 1 배포 전 | 사용자 담당. 없어도 구현과 테스트는 끝난다 |
| 마스코트 사용 조건 확인 | Phase 1 배포 전 | 사용자 담당. 총학이나 학교 홍보 부서에 확인 |
| 실제 Supabase 연결과 동시 접속 확인 | Phase 1 배포 직후 | 로컬 테스트 DB로만 확인한 상태 |
| 방명록 보관 기간과 삭제 | Phase 2 (행사 종료 후 정리) | 총학과 협의 |
