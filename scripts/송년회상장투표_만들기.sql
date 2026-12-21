-- ══════════════════════════════════════════════════════════════
--  2026 진주텃밭 임직원 송년회 「우리끼리 상장」 현장 투표 (2026-12-21 만듦)
--  투표 화면: jjcoop.co.kr/vote/          (휴대폰, QR)
--  결과판:   jjcoop.co.kr/vote/board.html (TV, 2초마다 새로 셈)
--
--  【하는 법】 Supabase → 진주텃밭 프로젝트 → SQL Editor → 전부 붙여넣고 Run
--   (「잠재적 문제 감지」 창이 뜨면 한 번 더 눌러 실행) · 두 번 실행해도 안전합니다.
--
--  【지키는 것】
--   - 개인정보는 받지 않습니다. 상 세 가지에 적은 이름만 쌓습니다.
--   - 휴대폰(브라우저)마다 표 한 장. 다시 보내면 새로 쌓지 않고 앞 표를 바꿉니다.
--   - 이름은 띄어쓰기와 끝의 「님」을 떼고 셉니다 (전 은미 님 = 전은미).
--   - 마감·모두 지우기는 결과판 「관리」에서, 절임배추 담당자 화면 비밀번호로 (kimjang_desk_check).
-- ══════════════════════════════════════════════════════════════


-- ── 1. 표 ─────────────────────────────────────────────────────
create table if not exists public.vote2026_ballots (
  id          bigint      generated always as identity primary key,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  device      text        not null unique,   -- 휴대폰마다 무작위 번호
  a           text,                           -- 버팀목상
  b           text,                           -- 웃음보따리상
  c           text,                           -- 해결사상
  changes     int         not null default 0
);
alter table public.vote2026_ballots enable row level security;
revoke all on public.vote2026_ballots from anon, authenticated;

create table if not exists public.vote2026_setting (
  id   int     primary key default 1 check (id = 1),
  open boolean not null default true
);
insert into public.vote2026_setting (id, open) values (1, true) on conflict (id) do nothing;
alter table public.vote2026_setting enable row level security;
revoke all on public.vote2026_setting from anon, authenticated;


-- ── 2. 이름 고르기 (띄어쓰기·끝의 「님」 떼기) ─────────────────
create or replace function public.vote2026_norm(t text)
returns text language sql immutable as $$
  select nullif(regexp_replace(regexp_replace(coalesce(t,''), '\s+', '', 'g'), '님$', ''), '');
$$;


-- ── 3. 투표하기 (휴대폰 화면은 이것만 부른다) ─────────────────
create or replace function public.vote2026_submit(p_device text, p_a text, p_b text, p_c text)
returns json language plpgsql security definer set search_path = public as $$
declare
  va text := public.vote2026_norm(p_a);
  vb text := public.vote2026_norm(p_b);
  vc text := public.vote2026_norm(p_c);
  old_id bigint;
begin
  if not coalesce((select open from public.vote2026_setting where id = 1), true) then
    raise exception '투표를 마감했습니다.' using errcode = '23514';
  end if;
  if coalesce(p_device,'') !~ '^[A-Za-z0-9-]{16,64}$' then
    raise exception '화면을 새로 고친 뒤 다시 눌러 주세요.' using errcode = '23514';
  end if;
  if va is null and vb is null and vc is null then
    raise exception '이름을 하나 이상 적어 주세요.' using errcode = '23514';
  end if;
  if char_length(coalesce(va,'')) > 12 or char_length(coalesce(vb,'')) > 12 or char_length(coalesce(vc,'')) > 12
     or concat(va,vb,vc) ~* '(https?://|www\.|[<>])' then
    raise exception '이름은 12자 안으로 적어 주세요.' using errcode = '23514';
  end if;
  if (select count(*) from public.vote2026_ballots where updated_at > now() - interval '1 minute') >= 80 then
    raise exception '잠시 뒤에 다시 눌러 주세요.' using errcode = '23514';
  end if;

  select id into old_id from public.vote2026_ballots where device = p_device;
  if old_id is null then
    insert into public.vote2026_ballots (device, a, b, c) values (p_device, va, vb, vc);
    return json_build_object('ok', true, 'changed', false);
  end if;
  update public.vote2026_ballots set a = va, b = vb, c = vc,
         changes = changes + 1, updated_at = now() where id = old_id;
  return json_build_object('ok', true, 'changed', true);
end
$$;
revoke all on function public.vote2026_submit(text,text,text,text) from public;
grant execute on function public.vote2026_submit(text,text,text,text) to anon;


-- ── 4. 결과 세기 (결과판·투표 화면이 부른다. 누가 누구를 찍었는지는 안 나간다) ──
create or replace function public.vote2026_tally()
returns json language sql security definer set search_path = public as $$
  select json_build_object(
    'open',   coalesce((select open from public.vote2026_setting where id = 1), true),
    'voters', (select count(*) from public.vote2026_ballots),
    'a', coalesce((select json_agg(json_build_object('name', name, 'n', n) order by n desc, name) from
            (select a as name, count(*) n from public.vote2026_ballots where a is not null group by a) x), '[]'::json),
    'b', coalesce((select json_agg(json_build_object('name', name, 'n', n) order by n desc, name) from
            (select b as name, count(*) n from public.vote2026_ballots where b is not null group by b) x), '[]'::json),
    'c', coalesce((select json_agg(json_build_object('name', name, 'n', n) order by n desc, name) from
            (select c as name, count(*) n from public.vote2026_ballots where c is not null group by c) x), '[]'::json));
$$;
revoke all on function public.vote2026_tally() from public;
grant execute on function public.vote2026_tally() to anon;


-- ── 5. 관리: 마감 / 다시 열기 ─────────────────────────────────
create or replace function public.vote2026_desk_set_open(p_pass text, p_open boolean)
returns json language plpgsql security definer set search_path = public as $$
declare err text;
begin
  err := public.kimjang_desk_check(p_pass);
  if err is not null then return json_build_object('error', err); end if;
  update public.vote2026_setting set open = coalesce(p_open, true) where id = 1;
  return json_build_object('ok', true, 'open', coalesce(p_open, true));
end
$$;
revoke all on function public.vote2026_desk_set_open(text,boolean) from public;
grant execute on function public.vote2026_desk_set_open(text,boolean) to anon;


-- ── 6. 관리: 모두 지우기 (연습 투표를 지울 때) ────────────────
create or replace function public.vote2026_desk_clear(p_pass text)
returns json language plpgsql security definer set search_path = public as $$
declare err text; n int;
begin
  err := public.kimjang_desk_check(p_pass);
  if err is not null then return json_build_object('error', err); end if;
  delete from public.vote2026_ballots where true;
  get diagnostics n = row_count;
  return json_build_object('ok', true, 'deleted', n);
end
$$;
revoke all on function public.vote2026_desk_clear(text) from public;
grant execute on function public.vote2026_desk_clear(text) to anon;


-- ── 7. 홈페이지가 바로 알아보게 ───────────────────────────────
notify pgrst, 'reload schema';

-- 확인: select public.vote2026_tally();  → {"open" : true, "voters" : 0, "a" : [], ...}
