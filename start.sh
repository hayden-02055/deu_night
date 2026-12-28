#!/bin/sh
# 설정이 없거나 틀리면 서버를 시작하지 않는다 (SDD Phase 2 결정 C).
# 설정 없이 뜨면 미리보기 모드가 되어 사람들이 남긴 글이 저장되지 않는다.
# 값은 절대 출력하지 않는다. 변수 이름만 쓴다.
set -u

fail() { echo "CONFIG_ERROR: $1" >&2; exit 1; }

# 값 전체가 한 줄이고 형식과 일치해야 한다.
# grep 은 줄 단위로 검사하므로, 줄바꿈이 든 값은 grep 앞에서 따로 거른다.
valid() {
  case "$1" in
    *'
'*) return 1 ;;
  esac
  printf '%s' "$1" | grep -Eq "$2"
}

valid "${SUPABASE_URL-}" '^https://[a-z0-9-]+\.supabase\.co$' || fail SUPABASE_URL
valid "${SUPABASE_KEY-}" '^sb_publishable_[A-Za-z0-9_-]+$' || fail SUPABASE_KEY

export PORT="${PORT:-8080}"
exec caddy run --config /etc/caddy/Caddyfile --adapter caddyfile
