#!/bin/sh
# 스모크 테스트 S1–S5 (SDD Phase 2 §9). 로컬 컨테이너와 실제 배포 주소에 같이 쓴다.
# 사용법: sh scripts/smoke.sh <기준 URL>      예) sh scripts/smoke.sh https://night.up.railway.app
# 하나라도 실패하면 종료 코드 1.
set -u

BASE="${1:?사용법: sh scripts/smoke.sh <기준 URL>}"
BASE="${BASE%/}"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
NL='
'
fails=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1: $2"; fails=$((fails + 1)); }

# get <경로> [curl 인자...] → 상태 코드 출력, 헤더는 $TMP/h, 본문은 $TMP/b
get() {
  p=$1; shift
  curl -sS --max-time 15 -o "$TMP/b" -D "$TMP/h" -w '%{http_code}' "$@" "$BASE$p" 2>"$TMP/err" || true
}
# hdr <이름> → 마지막 응답의 헤더 값
hdr() { tr -d '\r' < "$TMP/h" | grep -i "^$1:" | tail -n 1 | cut -d: -f2- | sed 's/^ *//'; }

# S1 /healthz 가 200 과 ok
s=$(get /healthz)
if [ "$s" = 200 ] && [ "$(cat "$TMP/b")" = ok ]; then pass S1; else fail S1 "상태 $s, 본문 '$(head -c 40 "$TMP/b")'"; fi

# S2 / 가 200 이고 "우리 여기서" 포함
s=$(get /)
if [ "$s" = 200 ] && grep -qF '우리 여기서' "$TMP/b"; then pass S2; else fail S2 "상태 $s 또는 제목 없음"; fi

# S3 /config.js 가 no-store, text/javascript 이고 url, key 가 6절 형식
s=$(get /config.js)
body=$(cat "$TMP/b")
re='^window\.NIGHT_CONFIG=\{"url":"https://[a-z0-9-]+\.supabase\.co","key":"sb_publishable_[A-Za-z0-9_-]+"\};$'
cc=$(hdr Cache-Control); ct=$(hdr Content-Type)
case "$body" in *"$NL"*) one=no ;; *) one=yes ;; esac
if [ "$s" = 200 ] && [ "$cc" = no-store ] && [ "${ct%%;*}" = text/javascript ] && [ $one = yes ] && printf '%s' "$body" | grep -Eq "$re"; then
  pass S3
else
  # 본문에는 키가 들어 있으므로 출력하지 않는다
  fail S3 "상태 $s, Cache-Control '$cc', Content-Type '$ct', 형식 일치 여부만 확인 (본문은 출력하지 않음)"
fi

# S4 내부 파일이 공개되지 않는다
bad=""
for p in /Caddyfile /start.sh /schema.sql /docs/; do
  s=$(get "$p"); [ "$s" = 404 ] || bad="$bad $p=$s"
done
if [ -z "$bad" ]; then pass S4; else fail S4 "404 가 아님:$bad"; fi

# S5 / 에 gzip 압축과 nosniff
s=$(get / -H 'Accept-Encoding: gzip')
ce=$(hdr Content-Encoding); xc=$(hdr X-Content-Type-Options)
if [ "$s" = 200 ] && [ "$ce" = gzip ] && [ "$xc" = nosniff ]; then pass S5; else fail S5 "상태 $s, Content-Encoding '$ce', X-Content-Type-Options '$xc'"; fi

if [ $fails -eq 0 ]; then echo "스모크 테스트 통과 ($BASE)"; exit 0; fi
echo "스모크 테스트 실패 ${fails}건 ($BASE)"; exit 1
