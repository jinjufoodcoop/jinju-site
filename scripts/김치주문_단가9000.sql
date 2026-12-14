-- 2026-12-14 김장김치 단가 1kg 8,000 → 9,000원 (권주현 농가 무농약 배추)
-- 주문 넣는 함수의 금액 계산만 바꾼다. 권한(누가 부를 수 있나)은 그대로 남는다.
do $x$
declare d text;
begin
  select pg_get_functiondef('public.place_kimchi_order(text,text,int,int,int,text,date,text,text,text,text,text,text)'::regprocedure) into d;
  if position('kg * 8000 + fee' in d) = 0 then raise exception '바꿀 곳을 못 찾았습니다'; end if;
  execute replace(d, 'kg * 8000 + fee', 'kg * 9000 + fee');
end
$x$;
notify pgrst, 'reload schema';
