-- ══════════════════════════════════════════════════════════════
--  2026 친환경 절임배추 특별 주문 (산청 권주현 농가) — 한정 50상자
--  주문 페이지: jjcoop.co.kr/2026친환경절임배추/   (문자용 짧은 주소 jjcoop.co.kr/eco)
--  담당자 화면: jjcoop.co.kr/2026친환경절임배추/desk.html
--
--  【하는 법】 Supabase → SQL Editor → 이 파일 전부 붙여넣기 → Run
--             (「잠재적 문제 감지」 창이 뜨면 한 번 더 눌러 실행). 두 번 실행해도 안전합니다.
--
--  【지키는 것】
--   - (2026-12-21) 김치속은 재고가 없어 마감 — 서버가 김치속 주문을 거절합니다.
--   - 친환경 절임배추 20kg 48,000원(일반 절임배추 값) · 김치속 7kg 97,000원(정가) · 택배비 무료.
--   - 🔴 친환경 절임배추는 모두 50상자까지만. 취소 표시한 주문은 빼고 셉니다
--     (취소하면 그만큼 다시 주문할 수 있게 됩니다). 동시에 눌러도 50을 넘지 않게 잠그고 셉니다.
--   - 50상자가 다 나가면 주문 페이지에 「모두 나갔습니다」가 뜨고 주문이 막힙니다.
--   - 수령: 12/21(월) 금산점·초전점·진양호점 / 택배는 12/21(월) 발송 → 12/22(화) 도착.
--   - (2026-12-21 바꿈) 저절로 닫히는 시각은 없앴습니다. 담당자 화면 「주문 받기 멈추기」로 닫습니다.
--   - 담당자 화면 비밀번호는 절임배추 담당자 화면과 같은 것 (kimjang_desk_check).
-- ══════════════════════════════════════════════════════════════

create table if not exists public.eco_orders (
  id              bigint      generated always as identity primary key,
  created_at      timestamptz not null default now(),
  orderer_name    text        not null,
  orderer_phone   text        not null,
  q_eco           int         not null default 0,  -- 친환경 절임배추 20kg 상자
  q_sok           int         not null default 0,  -- 김치속 7kg 상자
  place           text        not null,            -- 금산점 / 초전점 / 진양호점 / 택배
  pickup_date     date        not null,            -- 매장 12/21, 택배 도착 12/22
  recipient_name  text,
  recipient_phone text,
  zipcode         text,
  address         text,
  address_detail  text,
  total_amount    int         not null,
  memo            text,
  paid            boolean     not null default false,
  paid_date       date,
  payer_name      text,
  done            boolean     not null default false,
  canceled        boolean     not null default false,
  staff_note      text
);
create index if not exists eco_orders_created_idx on public.eco_orders (created_at desc);
alter table public.eco_orders enable row level security;
revoke all on public.eco_orders from anon, authenticated;

create table if not exists public.eco_setting (
  id    int     primary key default 1 check (id = 1),
  open  boolean not null default true,
  limit_boxes int not null default 50
);
insert into public.eco_setting (id, open, limit_boxes) values (1, true, 50) on conflict (id) do nothing;
alter table public.eco_setting enable row level security;
revoke all on public.eco_setting from anon, authenticated;

-- 남은 상자 수 (취소 뺌)
create or replace function public.eco_left()
returns int
language sql
security definer
set search_path = public
as $$
  select greatest(0,
    coalesce((select limit_boxes from public.eco_setting where id = 1), 50)
    - coalesce((select sum(q_eco) from public.eco_orders where not canceled), 0))::int;
$$;
revoke all on function public.eco_left() from public;

-- 주문 페이지가 처음에 부르는 것: 열림 여부 · 남은 상자
create or replace function public.eco_status()
returns json
language sql
security definer
set search_path = public
as $$
  select json_build_object(
    'open', coalesce((select open from public.eco_setting where id = 1), true),
    'left', public.eco_left(),
    'limit', coalesce((select limit_boxes from public.eco_setting where id = 1), 50));
$$;
revoke all on function public.eco_status() from public;
grant execute on function public.eco_status() to anon;

-- 주문 넣기
create or replace function public.place_eco_order(
  p_orderer_name text, p_orderer_phone text,
  p_q_eco int, p_q_sok int,
  p_place text,
  p_recipient_name text, p_recipient_phone text,
  p_zipcode text, p_address text, p_address_detail text,
  p_memo text
) returns json
language plpgsql
security definer
set search_path = public
as $$
declare
  a int := coalesce(p_q_eco, 0);
  b int := coalesce(p_q_sok, 0);
  is_ship boolean := (p_place = '택배');
  d date;
  total int;
  lft int;
  new_id bigint;
begin
  if not coalesce((select open from public.eco_setting where id = 1), true) then
    raise exception '주문을 마감했습니다. 고맙습니다.' using errcode = '23514';
  end if;
  if char_length(btrim(coalesce(p_orderer_name,''))) not between 1 and 20 then
    raise exception '이름을 확인해 주세요.' using errcode = '23514';
  end if;
  if regexp_replace(coalesce(p_orderer_phone,''), '[^0-9]', '', 'g') !~ '^0[0-9]{8,10}$' then
    raise exception '전화번호를 확인해 주세요.' using errcode = '23514';
  end if;
  if a not between 0 and 10 or b not between 0 and 10 or a + b = 0 then
    raise exception '수량을 확인해 주세요. (한 품목 10상자까지)' using errcode = '23514';
  end if;
  if coalesce(p_place,'') not in ('금산점','초전점','진양호점','택배') then
    raise exception '받으실 곳을 골라 주세요.' using errcode = '23514';
  end if;
  if b > 0 then   -- 2026-12-21 김치속 재고 없어 마감 (은미님)
    raise exception '김치속은 재고가 없어 마감했습니다. 절임배추만 주문해 주세요.' using errcode = '23514';
  end if;
  if char_length(coalesce(p_memo,'')) > 300 then
    raise exception '요청사항이 너무 깁니다.' using errcode = '23514';
  end if;
  if is_ship then
    d := date '2026-12-22';
    if char_length(btrim(coalesce(p_recipient_name,''))) not between 1 and 20
       or regexp_replace(coalesce(p_recipient_phone,''), '[^0-9]', '', 'g') !~ '^0[0-9]{8,10}$' then
      raise exception '받는 분 이름과 전화번호를 확인해 주세요.' using errcode = '23514';
    end if;
    if char_length(btrim(coalesce(p_address,''))) not between 5 and 200
       or char_length(coalesce(p_address_detail,'')) > 100
       or char_length(coalesce(p_zipcode,'')) > 10 then
      raise exception '받는 주소를 확인해 주세요.' using errcode = '23514';
    end if;
  else
    d := date '2026-12-21';
  end if;

  if (select count(*) from public.eco_orders where created_at > now() - interval '1 minute') >= 20 then
    raise exception '잠시 뒤에 다시 눌러 주세요.' using errcode = '23514';
  end if;

  -- 동시에 여러 분이 눌러도 50상자를 넘지 않게: 한 번에 한 주문씩 세고 넣는다
  perform pg_advisory_xact_lock(hashtext('eco_orders_limit'));
  lft := public.eco_left();
  if a > 0 and lft <= 0 then
    raise exception '준비한 친환경 절임배추가 모두 나갔습니다. 고맙습니다.' using errcode = '23514';
  end if;
  if a > lft then
    raise exception '친환경 절임배추가 %상자 남았습니다. 수량을 줄여 다시 눌러 주세요.', lft using errcode = '23514';
  end if;

  total := a * 48000 + b * 97000;   -- 택배비 무료 (진주텃밭 부담)

  insert into public.eco_orders (orderer_name, orderer_phone, q_eco, q_sok, place, pickup_date,
    recipient_name, recipient_phone, zipcode, address, address_detail, total_amount, memo)
  values (btrim(p_orderer_name), btrim(p_orderer_phone), a, b, p_place, d,
    case when is_ship then btrim(p_recipient_name) end,
    case when is_ship then btrim(p_recipient_phone) end,
    case when is_ship then nullif(btrim(coalesce(p_zipcode,'')),'') end,
    case when is_ship then btrim(p_address) end,
    case when is_ship then nullif(btrim(coalesce(p_address_detail,'')),'') end,
    total, nullif(btrim(coalesce(p_memo,'')),''))
  returning id into new_id;

  return json_build_object('order_no', new_id, 'total', total, 'left', public.eco_left());
end
$$;
revoke all on function public.place_eco_order(text,text,int,int,text,text,text,text,text,text,text) from public;
grant execute on function public.place_eco_order(text,text,int,int,text,text,text,text,text,text,text) to anon;

-- 담당자: 목록
create or replace function public.eco_desk_list(p_pass text)
returns json
language plpgsql
security definer
set search_path = public
as $$
declare err text;
begin
  err := public.kimjang_desk_check(p_pass);
  if err is not null then return json_build_object('error', err); end if;
  return json_build_object(
    'open', coalesce((select open from public.eco_setting where id = 1), true),
    'closed_by_time', false,
    'left', public.eco_left(),
    'limit', coalesce((select limit_boxes from public.eco_setting where id = 1), 50),
    'orders', coalesce((
      select json_agg(o order by o.id desc) from (
        select id, created_at, orderer_name, orderer_phone, q_eco, q_sok, place, pickup_date,
               recipient_name, recipient_phone, zipcode, address, address_detail,
               total_amount, memo, paid, paid_date, payer_name, done, canceled, staff_note
        from public.eco_orders) o), '[]'::json));
end
$$;
revoke all on function public.eco_desk_list(text) from public;
grant execute on function public.eco_desk_list(text) to anon;

-- 담당자: 입금확인 · 수령/발송 · 취소 · 메모
create or replace function public.eco_desk_mark(
  p_pass text, p_id bigint, p_field text, p_value boolean,
  p_date date default null, p_text text default null)
returns json
language plpgsql
security definer
set search_path = public
as $$
declare err text; q int;
begin
  err := public.kimjang_desk_check(p_pass);
  if err is not null then return json_build_object('error', err); end if;
  if p_field = 'paid' then
    update public.eco_orders
       set paid = coalesce(p_value,false),
           paid_date  = case when coalesce(p_value,false) then coalesce(p_date, (now() at time zone 'Asia/Seoul')::date) end,
           payer_name = case when coalesce(p_value,false) then nullif(btrim(coalesce(p_text,'')),'') end
     where id = p_id;
  elsif p_field = 'done' then
    update public.eco_orders set done = coalesce(p_value,false) where id = p_id;
  elsif p_field = 'canceled' then
    if not coalesce(p_value,false) then
      -- 취소를 풀 때도 50상자를 넘지 않게
      perform pg_advisory_xact_lock(hashtext('eco_orders_limit'));
      select q_eco into q from public.eco_orders where id = p_id and canceled;
      if q is not null and q > public.eco_left() then
        return json_build_object('error', '취소를 풀면 50상자를 넘습니다. (남은 ' || public.eco_left() || '상자)');
      end if;
    end if;
    update public.eco_orders set canceled = coalesce(p_value,false) where id = p_id;
  elsif p_field = 'note' then
    update public.eco_orders set staff_note = nullif(left(btrim(coalesce(p_text,'')),300),'') where id = p_id;
  else
    return json_build_object('error', '바꿀 수 없는 칸입니다.');
  end if;
  if not found then return json_build_object('error', '그 주문을 찾지 못했습니다.'); end if;
  return json_build_object('ok', true);
end
$$;
revoke all on function public.eco_desk_mark(text,bigint,text,boolean,date,text) from public;
grant execute on function public.eco_desk_mark(text,bigint,text,boolean,date,text) to anon;

-- 담당자: 주문 받기 멈추기 / 다시 열기
create or replace function public.eco_desk_set_open(p_pass text, p_open boolean)
returns json
language plpgsql
security definer
set search_path = public
as $$
declare err text;
begin
  err := public.kimjang_desk_check(p_pass);
  if err is not null then return json_build_object('error', err); end if;
  update public.eco_setting set open = coalesce(p_open, true) where id = 1;
  return json_build_object('ok', true, 'open', coalesce(p_open, true));
end
$$;
revoke all on function public.eco_desk_set_open(text,boolean) from public;
grant execute on function public.eco_desk_set_open(text,boolean) to anon;

notify pgrst, 'reload schema';

-- 확인: select public.eco_status();  →  {"open" : true, "left" : 50, "limit" : 50}
