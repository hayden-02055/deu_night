-- 밤샘 방명록: Supabase > SQL Editor 에 통째로 붙여넣고 Run
-- 1) 맨 아래 '여기에-운영-암호' 를 12자 이상 암호로 바꾼 뒤 실행하세요.
create extension if not exists pgcrypto with schema extensions;

create table if not exists public.guestbook (
  id bigint generated always as identity primary key,
  nickname text not null check (char_length(nickname) between 1 and 12),
  message text not null check (char_length(message) between 1 and 80),
  client_id uuid not null,
  hidden boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists guestbook_client on public.guestbook (client_id, created_at desc);
create index if not exists guestbook_time on public.guestbook (created_at desc);

create table if not exists public.headcount (
  at timestamptz primary key,
  n int not null check (n between 0 and 20000)
);
create table if not exists public.night_admin (
  id int primary key check (id = 1),
  hash text not null
);

-- 테이블 직접 접근은 전부 막고, 아래 함수로만 읽고 씁니다.
alter table public.guestbook enable row level security;
alter table public.headcount enable row level security;
alter table public.night_admin enable row level security;
revoke all on public.guestbook, public.headcount, public.night_admin from anon, authenticated;

create or replace function public.night_feed(after_id bigint default 0)
returns json language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'total', (select count(*) from public.guestbook where not hidden),
    'messages', coalesce((select json_agg(m) from (
        select id, nickname, message, created_at from public.guestbook
        where not hidden and id > after_id order by id desc limit 100) m), '[]'::json),
    'hidden', coalesce((select json_agg(h.id) from (
        select id from public.guestbook where hidden order by id desc limit 200) h), '[]'::json),
    'counts', coalesce((select json_agg(c) from (
        select at, n from public.headcount order by at) c), '[]'::json));
$$;

create or replace function public.night_sign(nick text, msg text, client uuid)
returns bigint language plpgsql security definer set search_path = '' as $$
declare new_id bigint;
begin
  nick := btrim(regexp_replace(coalesce(nick,''), '\s+', ' ', 'g'));
  msg  := btrim(regexp_replace(coalesce(msg,''),  '\s+', ' ', 'g'));
  if client is null or char_length(nick) not between 1 and 12 or char_length(msg) not between 1 and 80 then
    raise exception 'BAD_INPUT'; end if;
  if (nick || ' ' || msg) ~ '01[0-9][-. ]?[0-9]{3,4}[-. ]?[0-9]{4}' then
    raise exception 'PHONE'; end if;
  if exists (select 1 from public.guestbook where client_id = client and created_at > now() - interval '20 seconds') then
    raise exception 'TOO_FAST'; end if;
  if (select count(*) from public.guestbook where created_at > now() - interval '10 seconds') >= 100 then
    raise exception 'BUSY'; end if;
  insert into public.guestbook (nickname, message, client_id) values (nick, msg, client) returning id into new_id;
  return new_id;
end $$;

create or replace function public.night_admin_ok(pass text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.night_admin where hash = extensions.crypt(pass, hash));
$$;
create or replace function public.night_add_count(pass text, people int)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.night_admin_ok(pass) then raise exception 'WRONG_PASS'; end if;
  insert into public.headcount (at, n) values (date_trunc('minute', now()), people)
  on conflict (at) do update set n = excluded.n;
end $$;
create or replace function public.night_hide(pass text, target bigint)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.night_admin_ok(pass) then raise exception 'WRONG_PASS'; end if;
  update public.guestbook set hidden = true where id = target;
end $$;

revoke execute on function public.night_admin_ok(text) from public, anon, authenticated;
grant execute on function public.night_feed(bigint), public.night_sign(text,text,uuid),
  public.night_add_count(text,int), public.night_hide(text,bigint) to anon, authenticated;

-- 언론 보도에 나온 인원 (뉴스1 20:11·22:28, 뉴시스 02:00)
insert into public.headcount (at, n) values
  ('2026-12-28 20:11+09', 600), ('2026-12-28 22:28+09', 800), ('2026-12-29 02:00+09', 1124)
on conflict (at) do nothing;

do $$
declare pass text := '여기에-운영-암호';
begin
  if pass = '여기에-' || '운영-암호' or char_length(pass) < 12 then
    raise exception '운영 암호를 12자 이상으로 바꾼 뒤 다시 실행하세요'; end if;
  insert into public.night_admin values (1, extensions.crypt(pass, extensions.gen_salt('bf', 10)))
  on conflict (id) do update set hash = excluded.hash;
end $$;
