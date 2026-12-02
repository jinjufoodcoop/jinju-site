-- ══════════════════════════════════════════════════════════════
--  진주텃밭 조합원 유형 테스트 TBTI — 결과 저장 · 운영자 통계
--  테스트 페이지: jjcoop.co.kr/tbti/   회차 링크: jjcoop.co.kr/tbti1 (1차 12/16) · jjcoop.co.kr/tbti2 (2차 12/21)
--  운영자 통계:   jjcoop.co.kr/tbti/desk.html
--
--  【하는 법】 Supabase → 진주텃밭 프로젝트 → SQL Editor → 전부 붙여넣고 Run
--   (「잠재적 문제 감지」 창이 뜨면 한 번 더 눌러 실행) · 두 번 실행해도 안전합니다.
--
--  【지키는 것】 (기획안 13절)
--   - 이름·전화번호·조합원 번호는 받지 않습니다. 문항별 응답·유형별 점수·대표 유형·회차·완료 일시만 저장.
--   - 점수는 서버가 응답을 보고 다시 계산합니다 (페이지가 보낸 점수를 믿지 않음).
--   - 결과를 본 응답만 들어옵니다. 같은 테스트 번호(cid)는 한 번만 저장 → 새로고침·그림 저장으로 중복 안 됨.
--   - 홈페이지에서는 「넣기」만 됩니다. 통계는 운영자 비밀번호(절임배추 담당자 화면과 같은 것)로만, 묶은 숫자만 보여 줍니다.
-- ══════════════════════════════════════════════════════════════


-- ── 1. 결과 표 ────────────────────────────────────────────────
create table if not exists public.tbti2026_results (
  id          bigint      generated always as identity primary key,
  created_at  timestamptz not null default now(),        -- 완료 일시
  cid         uuid        not null unique,                -- 테스트 한 번마다 새 번호 (중복 막기)
  round       text        not null check (round in ('1','2','0')),  -- 1 = 1차 12/16 · 2 = 2차 12/21 · 0 = 회차 없는 링크
  answers     smallint[]  not null,                       -- 7문항, 고른 선택지 번호 1~5
  s_h smallint not null, s_e smallint not null, s_a smallint not null, s_r smallint not null, s_v smallint not null,
  top         text        not null                         -- 대표 유형: 'H' 또는 동점이면 'H+A'
);
alter table public.tbti2026_results enable row level security;
revoke all on public.tbti2026_results from anon, authenticated;


-- ── 2. 결과 넣기 (홈페이지는 이것만 부를 수 있다) ─────────────
create or replace function public.tbti2026_submit(p_cid uuid, p_round text, p_answers int[])
returns json language plpgsql security definer set search_path = public as $$
declare
  -- 기획안 7절 채점표: 문항마다 ①~⑤ 의 유형
  map text[] := array['HEARV','AERVH','HVARE','AVEHR','RVAHE','EHVRA','REHAV'];
  h int := 0; e int := 0; a int := 0; r int := 0; v int := 0;
  code text; mx int; t text := ''; i int;
begin
  if p_cid is null then raise exception '잘못된 요청입니다.' using errcode = '23514'; end if;
  if coalesce(p_round,'') not in ('1','2','0') then raise exception '잘못된 회차입니다.' using errcode = '23514'; end if;
  if p_answers is null or array_length(p_answers,1) is distinct from 7 then
    raise exception '7문항에 모두 답해야 합니다.' using errcode = '23514';
  end if;
  for i in 1..7 loop
    if p_answers[i] is null or p_answers[i] not between 1 and 5 then
      raise exception '답이 올바르지 않습니다.' using errcode = '23514';
    end if;
    code := substr(map[i], p_answers[i], 1);
    if code = 'H' then h := h+1; elsif code = 'E' then e := e+1; elsif code = 'A' then a := a+1;
    elsif code = 'R' then r := r+1; else v := v+1; end if;
  end loop;
  mx := greatest(h,e,a,r,v);
  if h = mx then t := t || '+H'; end if;
  if e = mx then t := t || '+E'; end if;
  if a = mx then t := t || '+A'; end if;
  if r = mx then t := t || '+R'; end if;
  if v = mx then t := t || '+V'; end if;
  t := substr(t, 2);

  if (select count(*) from public.tbti2026_results where created_at > now() - interval '1 minute') >= 200 then
    raise exception '잠시 뒤에 다시 눌러 주세요.' using errcode = '23514';
  end if;

  insert into public.tbti2026_results (cid, round, answers, s_h, s_e, s_a, s_r, s_v, top)
  values (p_cid, p_round, p_answers::smallint[], h, e, a, r, v, t)
  on conflict (cid) do nothing;
  return json_build_object('ok', true, 'top', t);
end
$$;
revoke all on function public.tbti2026_submit(uuid,text,int[]) from public;
grant execute on function public.tbti2026_submit(uuid,text,int[]) to anon;


-- ── 3. 운영자: 통계 (묶은 숫자만. 한 사람 한 사람의 응답은 내보내지 않는다) ──
create or replace function public.tbti2026_desk_stats(p_pass text)
returns json language plpgsql security definer set search_path = public as $$
declare err text;
begin
  err := public.kimjang_desk_check(p_pass);
  if err is not null then return json_build_object('error', err); end if;
  return json_build_object(
    'now', now(),
    'rounds', coalesce((select json_agg(x order by x.round) from (
        select round,
               count(*)                                   as n,
               count(*) filter (where top = 'H')          as top_h,
               count(*) filter (where top = 'E')          as top_e,
               count(*) filter (where top = 'A')          as top_a,
               count(*) filter (where top = 'R')          as top_r,
               count(*) filter (where top = 'V')          as top_v,
               count(*) filter (where top like '%+%')     as combo,
               sum(s_h) as sum_h, sum(s_e) as sum_e, sum(s_a) as sum_a, sum(s_r) as sum_r, sum(s_v) as sum_v,
               max(created_at)                            as last_at
        from public.tbti2026_results group by round) x), '[]'::json),
    'combos', coalesce((select json_agg(y order by y.n desc) from (
        select round, top, count(*) as n from public.tbti2026_results
        where top like '%+%' group by round, top) y), '[]'::json));
end
$$;
revoke all on function public.tbti2026_desk_stats(text) from public;
grant execute on function public.tbti2026_desk_stats(text) to anon;


-- ── 4. 홈페이지가 바로 알아보게 ───────────────────────────────
notify pgrst, 'reload schema';

-- 확인: select count(*) from public.tbti2026_results;
-- 시험한 것 지우기 (예): delete from public.tbti2026_results where id = 1;
