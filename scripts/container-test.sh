#!/bin/sh
# npm run test:container — night 이미지로 S1–S7 을 검사한다 (SDD Phase 2 §9).
# 가짜 값만 쓰고 실제 Supabase 에는 요청하지 않는다. 끝나면 띄운 컨테이너를 모두 지운다.
# 먼저 docker build -t night . 가 필요하다.
set -u
cd "$(dirname "$0")/.."

IMAGE=night
URL=https://abc.supabase.co
KEY=sb_publishable_test
NL='
'
fails=0
cids=""
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1: $2"; fails=$((fails + 1)); }
cleanup() { for c in $cids; do docker rm -f "$c" >/dev/null 2>&1; done; }
trap cleanup EXIT
trap 'exit 130' INT TERM

docker image inspect "$IMAGE" >/dev/null 2>&1 || { echo "'$IMAGE' 이미지가 없어요. 먼저 docker build -t $IMAGE . 를 실행하세요." >&2; exit 1; }

# start <컨테이너 포트> [docker run 인자...] → CID, HOSTPORT 설정
start() {
  cport=$1; shift
  CID=$(docker run -d -p "127.0.0.1::$cport" "$@" "$IMAGE") || return 1
  cids="$cids $CID"
  HOSTPORT=$(docker port "$CID" "$cport/tcp" | head -n 1 | sed 's/.*://')
}
# wait_up <호스트 포트>: 최대 10초 동안 응답을 기다린다
wait_up() {
  i=0
  while [ $i -lt 50 ]; do
    curl -s -o /dev/null --max-time 1 "http://127.0.0.1:$1/healthz" && return 0
    i=$((i + 1)); sleep 0.2
  done
  return 1
}

# ── S1–S5: 올바른 가짜 값, PORT 없음(기본 8080) ─────────────────────
echo "── S1–S5"
if start 8080 -e SUPABASE_URL="$URL" -e SUPABASE_KEY="$KEY" && wait_up "$HOSTPORT"; then
  sh scripts/smoke.sh "http://127.0.0.1:$HOSTPORT" || fails=$((fails + 1))
else
  fail S1-S5 "컨테이너가 응답하지 않음"; docker logs "$CID" 2>&1 | tail -n 5
fi

# ── S6: 틀린 설정은 종료 코드 1, 출력에 CONFIG_ERROR, 값은 출력하지 않음 ──
echo "── S6"
# reject <설명> <기대하는 변수 이름> <출력에 나오면 안 되는 문자열|""> [docker run 인자...]
reject() {
  what=$1 var=$2 secret=$3; shift 3
  cid=$(docker run -d "$@" "$IMAGE") || { fail "S6 $what" "docker run 실패"; return; }
  cids="$cids $cid"
  i=0
  while [ "$(docker inspect -f '{{.State.Running}}' "$cid")" = true ] && [ $i -lt 50 ]; do i=$((i + 1)); sleep 0.2; done
  running=$(docker inspect -f '{{.State.Running}}' "$cid")
  code=$(docker inspect -f '{{.State.ExitCode}}' "$cid")
  out=$(docker logs "$cid" 2>&1)
  if [ "$running" = true ]; then fail "S6 $what" "10초 안에 종료되지 않음 (서버가 떴음)"; return; fi
  if [ "$code" != 1 ]; then fail "S6 $what" "종료 코드 $code"; return; fi
  case "$out" in *"CONFIG_ERROR: $var"*) ;; *) fail "S6 $what" "출력에 'CONFIG_ERROR: $var' 없음"; return ;; esac
  if [ -n "$secret" ]; then case "$out" in *"$secret"*) fail "S6 $what" "출력에 값이 노출됨"; return ;; esac; fi
  pass "S6 $what"
}
reject "변수 없음"        SUPABASE_URL ""
reject "sb_secret_x"      SUPABASE_KEY sb_secret_x      -e SUPABASE_URL="$URL" -e SUPABASE_KEY=sb_secret_x
reject "끝에 / 붙은 URL"  SUPABASE_URL abc.supabase.co  -e SUPABASE_URL="$URL/" -e SUPABASE_KEY="$KEY"
reject "따옴표 든 URL"    SUPABASE_URL 'abc".supabase'  -e SUPABASE_URL='https://abc".supabase.co' -e SUPABASE_KEY="$KEY"
reject "줄바꿈 든 URL"    SUPABASE_URL abc.supabase.co  -e SUPABASE_URL="$URL$NL$URL" -e SUPABASE_KEY="$KEY"

# ── S7: PORT=9123 이면 9123 포트에서 S1 ─────────────────────────────
echo "── S7"
if start 9123 -e PORT=9123 -e SUPABASE_URL="$URL" -e SUPABASE_KEY="$KEY" && wait_up "$HOSTPORT"; then
  b=$(curl -sS --max-time 5 -w ' %{http_code}' "http://127.0.0.1:$HOSTPORT/healthz")
  if [ "$b" = "ok 200" ]; then pass S7; else fail S7 "응답 '$b'"; fi
else
  fail S7 "9123 포트에서 응답하지 않음"; docker logs "$CID" 2>&1 | tail -n 5
fi

echo "──"
if [ $fails -eq 0 ]; then echo "컨테이너 테스트 통과 (S1–S7)"; exit 0; fi
echo "컨테이너 테스트 실패 ${fails}건"; exit 1
