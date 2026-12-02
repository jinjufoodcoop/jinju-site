-- ══════════════════════════════════════════════════════════════
--  2026 우수 이용 조합원 간담회 「늘 곁에 조합원 한자리」 — 참석 회신
--  회신 페이지: jjcoop.co.kr/2026늘곁에/   (문자용 짧은 주소 jjcoop.co.kr/neul)
--  담당자 화면: jjcoop.co.kr/2026늘곁에/desk.html
--
--  【하는 법】 Supabase → 진주텃밭 프로젝트 → SQL Editor → 전부 붙여넣고 Run
--   (「잠재적 문제 감지」 창이 뜨면 한 번 더 눌러 실행) · 두 번 실행해도 안전합니다.
--
--  【지키는 것】
--   - 홈페이지에서는 「회신 넣기」만 됩니다. 남의 회신(이름·전화)은 아무도 못 봅니다.
--   - 같은 휴대폰 번호로 다시 보내면 새로 쌓지 않고 앞 회신을 바꿉니다 (마음이 바뀐 분).
--   - 담당자 화면 비밀번호는 절임배추 담당자 화면과 같은 것을 씁니다 (kimjang_desk_check).
--   - 마감 날짜는 정하지 않았습니다. 담당자 화면의 「회신 받기 멈추기」로 닫고 엽니다.
-- ══════════════════════════════════════════════════════════════


-- ── 1. 회신 표 ────────────────────────────────────────────────
create table if not exists public.neul2026_rsvp (
  id          bigint      generated always as identity primary key,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  name        text        not null,
  phone       text        not null,             -- 적은 그대로
  phone_key   text        not null unique,      -- 숫자만 (같은 분 찾기용)
  choice      text        not null check (choice in ('1','2','maybe','no')),
                                                -- 1 = 1차(12/16 금산 사랑방) · 2 = 2차(12/21 클라운지)
                                                -- maybe = 아직 잘 모르겠어요 · no = 이번엔 어려워요
  message     text,                             -- 조합원 한마디
  changes     int         not null default 0,   -- 답을 바꾼 횟수
  contacted   boolean     not null default false, -- 직원이 다시 연락함
  staff_note  text
);
alter table public.neul2026_rsvp enable row level security;
revoke all on public.neul2026_rsvp from anon, authenticated;


-- ── 2. 회신 받기 열림/닫힘 ────────────────────────────────────
create table if not exists public.neul2026_setting (
  id   int     primary key default 1 check (id = 1),
  open boolean not null default true
);
insert into public.neul2026_setting (id, open) values (1, true) on conflict (id) do nothing;
alter table public.neul2026_setting enable row level security;
revoke all on public.neul2026_setting from anon, authenticated;

create or replace function public.neul2026_status()
returns json language sql security definer set search_path = public as $$
  select json_build_object('open', coalesce((select open from public.neul2026_setting where id = 1), true));
$$;
revoke all on function public.neul2026_status() from public;
grant execute on function public.neul2026_status() to anon;


-- ── 3. 회신 넣기 (홈페이지는 이것만 부를 수 있다) ─────────────
create or replace function public.neul2026_reply(
  p_name text, p_phone text, p_choice text, p_message text
) returns json
language plpgsql security definer set search_path = public as $$
declare
  k text := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  old_id bigint;
  new_id bigint;
begin
  if not coalesce((select open from public.neul2026_setting where id = 1), true) then
    raise exception '참석 회신을 마감했습니다. 문의 사무국 055-763-1243' using errcode = '23514';
  end if;
  if char_length(btrim(coalesce(p_name,''))) not between 1 and 20 then
    raise exception '이름을 확인해 주세요.' using errcode = '23514';
  end if;
  if k !~ '^0[0-9]{8,10}$' then
    raise exception '휴대폰 번호를 확인해 주세요.' using errcode = '23514';
  end if;
  if coalesce(p_choice,'') not in ('1','2','maybe','no') then
    raise exception '참석 여부를 골라 주세요.' using errcode = '23514';
  end if;
  if char_length(coalesce(p_message,'')) > 300 or coalesce(p_message,'') ~* '(https?://|www\.)' then
    raise exception '남기실 말씀은 300자 안으로, 인터넷 주소 없이 적어 주세요.' using errcode = '23514';
  end if;
  if (select count(*) from public.neul2026_rsvp where updated_at > now() - interval '1 minute') >= 30 then
    raise exception '잠시 뒤에 다시 눌러 주세요.' using errcode = '23514';
  end if;

  select id into old_id from public.neul2026_rsvp where phone_key = k;
  if old_id is null then
    insert into public.neul2026_rsvp (name, phone, phone_key, choice, message)
    values (btrim(p_name), btrim(p_phone), k, p_choice, nullif(btrim(coalesce(p_message,'')),''))
    returning id into new_id;
    return json_build_object('no', new_id, 'changed', false);
  else
    update public.neul2026_rsvp
       set name = btrim(p_name), phone = btrim(p_phone), choice = p_choice,
           message = coalesce(nullif(btrim(coalesce(p_message,'')),''), message),
           changes = changes + 1, updated_at = now()
     where id = old_id;
    return json_build_object('no', old_id, 'changed', true);
  end if;
end
$$;
revoke all on function public.neul2026_reply(text,text,text,text) from public;
grant execute on function public.neul2026_reply(text,text,text,text) to anon;


-- ── 4. 담당자: 회신 목록 ──────────────────────────────────────
create or replace function public.neul2026_desk_list(p_pass text)
returns json language plpgsql security definer set search_path = public as $$
declare err text;
begin
  err := public.kimjang_desk_check(p_pass);
  if err is not null then return json_build_object('error', err); end if;
  return json_build_object(
    'open', coalesce((select open from public.neul2026_setting where id = 1), true),
    'rows', coalesce((select json_agg(r order by r.updated_at desc) from (
        select id, created_at, updated_at, name, phone, choice, message, changes, contacted, staff_note
        from public.neul2026_rsvp) r), '[]'::json));
end
$$;
revoke all on function public.neul2026_desk_list(text) from public;
grant execute on function public.neul2026_desk_list(text) to anon;


-- ── 5. 담당자: 연락함 표시 · 메모 · 답 바꾸기(전화로 들은 것) · 지우기 ──
create or replace function public.neul2026_desk_mark(
  p_pass text, p_id bigint, p_field text, p_value boolean default null, p_text text default null)
returns json language plpgsql security definer set search_path = public as $$
declare err text;
begin
  err := public.kimjang_desk_check(p_pass);
  if err is not null then return json_build_object('error', err); end if;
  if p_field = 'contacted' then
    update public.neul2026_rsvp set contacted = coalesce(p_value,false) where id = p_id;
  elsif p_field = 'note' then
    update public.neul2026_rsvp set staff_note = nullif(left(btrim(coalesce(p_text,'')),300),'') where id = p_id;
  elsif p_field = 'choice' then
    if coalesce(p_text,'') not in ('1','2','maybe','no') then return json_build_object('error','고를 수 없는 답입니다.'); end if;
    update public.neul2026_rsvp set choice = p_text, changes = changes + 1, updated_at = now() where id = p_id;
  elsif p_field = 'delete' then
    delete from public.neul2026_rsvp where id = p_id;
  else
    return json_build_object('error', '바꿀 수 없는 칸입니다.');
  end if;
  if not found then return json_build_object('error', '그 회신을 찾지 못했습니다.'); end if;
  return json_build_object('ok', true);
end
$$;
revoke all on function public.neul2026_desk_mark(text,bigint,text,boolean,text) from public;
grant execute on function public.neul2026_desk_mark(text,bigint,text,boolean,text) to anon;


-- ── 6. 담당자: 회신 받기 멈추기 / 다시 열기 ───────────────────
create or replace function public.neul2026_desk_set_open(p_pass text, p_open boolean)
returns json language plpgsql security definer set search_path = public as $$
declare err text;
begin
  err := public.kimjang_desk_check(p_pass);
  if err is not null then return json_build_object('error', err); end if;
  update public.neul2026_setting set open = coalesce(p_open, true) where id = 1;
  return json_build_object('ok', true, 'open', coalesce(p_open, true));
end
$$;
revoke all on function public.neul2026_desk_set_open(text,boolean) from public;
grant execute on function public.neul2026_desk_set_open(text,boolean) to anon;


-- ── 7. 홈페이지가 바로 알아보게 ───────────────────────────────
notify pgrst, 'reload schema';

-- 확인: select public.neul2026_status();  → {"open" : true}
