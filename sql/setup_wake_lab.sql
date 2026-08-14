-- WAKE LAB MVP
-- ④ 展示連動度 / 展示不発耐性
-- ⑤ 出目成立条件分析
-- 既存 public.exhibition / public.race_results / public.pre_race_status を使用

create or replace function public.wake_lab_exhibition_profile(
  p_regno integer,
  p_days integer default 365
)
returns table (
  metric text,
  n bigint,
  good_n bigint,
  bad_n bigint,
  good_top3_rate numeric,
  bad_top3_rate numeric,
  raw_gap_pt numeric,
  course_adjusted_gap_pt numeric,
  bad_tolerance_rate numeric
)
language sql stable
as $$
with base as (
  select
    e.race_date,e.place_no,e.race_no,e.boat,e.course,e.regno,
    e.ex_time,e.total_time,e.ex_rank,e.total_rank,e.turn,e.straight,e.lap,
    rr.rank,
    rank() over(partition by e.race_date,e.place_no,e.race_no order by e.turn asc nulls last) as turn_rank,
    rank() over(partition by e.race_date,e.place_no,e.race_no order by e.straight asc nulls last) as straight_rank,
    rank() over(partition by e.race_date,e.place_no,e.race_no order by e.lap asc nulls last) as lap_rank
  from public.exhibition e
  join public.race_results rr
    on rr.race_date=e.race_date and rr.place_no=e.place_no and rr.race_no=e.race_no and rr.boat=e.boat
  where e.race_date >= current_date - greatest(coalesce(p_days,365),30)
    and rr.rank between 1 and 6
), course_base as (
  select course, avg((rank<=3)::int)::numeric as base_top3
  from base where course between 1 and 6 group by course
), mine as (
  select b.*, cb.base_top3
  from base b join course_base cb using(course)
  where b.regno=p_regno
), metric_rows as (
  select '展示タイム'::text metric, *, ex_rank::numeric metric_rank from mine
  union all select '合算タイム', *, total_rank::numeric from mine
  union all select '回り足', *, turn_rank::numeric from mine
  union all select '直線', *, straight_rank::numeric from mine
  union all select '1周', *, lap_rank::numeric from mine
), agg as (
  select metric,
    count(*) filter(where metric_rank is not null) n,
    count(*) filter(where metric_rank<=2) good_n,
    count(*) filter(where metric_rank>=5) bad_n,
    100*avg((rank<=3)::int) filter(where metric_rank<=2) good_top3_rate,
    100*avg((rank<=3)::int) filter(where metric_rank>=5) bad_top3_rate,
    100*avg(((rank<=3)::int - base_top3)) filter(where metric_rank<=2) good_adj,
    100*avg(((rank<=3)::int - base_top3)) filter(where metric_rank>=5) bad_adj
  from metric_rows group by metric
)
select metric,n,good_n,bad_n,
  round(good_top3_rate,1),round(bad_top3_rate,1),
  round(good_top3_rate-bad_top3_rate,1) raw_gap_pt,
  round(good_adj-bad_adj,1) course_adjusted_gap_pt,
  round(bad_top3_rate,1) bad_tolerance_rate
from agg order by case metric when '展示タイム' then 1 when '合算タイム' then 2 when '回り足' then 3 when '直線' then 4 else 5 end;
$$;

create or replace function public.wake_lab_exacta_condition_profile(
  p_first_course integer,
  p_second_course integer,
  p_kimarite text default null,
  p_days integer default 365
)
returns table (
  metric text,
  target_races bigint,
  base_races bigint,
  target_top_rate numeric,
  base_top_rate numeric,
  lift_pt numeric
)
language sql stable
as $$
with raceset as (
  select distinct rr.race_date,rr.place_no,rr.race_no
  from public.race_results rr
  where rr.race_date >= current_date - greatest(coalesce(p_days,365),30)
), rows as (
  select e.race_date,e.place_no,e.race_no,e.boat,e.course,e.ex_rank,e.total_rank,e.turn,e.straight,e.lap,
    rr.rank,rr.kimarite,prs.pre_avg_st,
    rank() over(partition by e.race_date,e.place_no,e.race_no order by e.turn asc nulls last) turn_rank,
    rank() over(partition by e.race_date,e.place_no,e.race_no order by e.straight asc nulls last) straight_rank,
    rank() over(partition by e.race_date,e.place_no,e.race_no order by e.lap asc nulls last) lap_rank,
    rank() over(partition by e.race_date,e.place_no,e.race_no order by prs.pre_avg_st asc nulls last) st_rank
  from public.exhibition e
  join public.race_results rr on rr.race_date=e.race_date and rr.place_no=e.place_no and rr.race_no=e.race_no and rr.boat=e.boat
  left join public.pre_race_status prs on prs.race_date=e.race_date and prs.place_no=e.place_no and prs.race_no=e.race_no and prs.boat=e.boat
  where e.race_date >= current_date - greatest(coalesce(p_days,365),30)
), winners as (
  select race_date,place_no,race_no,course as first_course,kimarite
  from rows where rank=1
), seconds as (
  select race_date,place_no,race_no,course as second_course
  from rows where rank=2
), candidate as (
  select r.*,
    (s.second_course=p_second_course) as target_hit
  from rows r
  join winners w using(race_date,place_no,race_no)
  join seconds s using(race_date,place_no,race_no)
  where w.first_course=p_first_course
    and r.course=p_second_course
    and (p_kimarite is null or p_kimarite='' or w.kimarite=p_kimarite)
), metric_rows as (
  select '展示タイム上位'::text metric, *, (ex_rank<=2) top_flag from candidate where ex_rank is not null
  union all select '合算タイム上位', *, (total_rank<=2) from candidate where total_rank is not null
  union all select '回り足上位', *, (turn_rank<=2) from candidate where turn_rank is not null
  union all select '直線上位', *, (straight_rank<=2) from candidate where straight_rank is not null
  union all select '1周上位', *, (lap_rank<=2) from candidate where lap_rank is not null
  union all select '平均ST上位', *, (st_rank<=2) from candidate where st_rank is not null
)
select metric,
  count(*) filter(where target_hit) target_races,
  count(*) base_races,
  round(100*avg(top_flag::int) filter(where target_hit),1) target_top_rate,
  round(100*avg(top_flag::int),1) base_top_rate,
  round(100*avg(top_flag::int) filter(where target_hit)-100*avg(top_flag::int),1) lift_pt
from metric_rows group by metric
order by lift_pt desc nulls last;
$$;

grant execute on function public.wake_lab_exhibition_profile(integer,integer) to anon,authenticated,service_role;
grant execute on function public.wake_lab_exacta_condition_profile(integer,integer,text,integer) to anon,authenticated,service_role;
notify pgrst, 'reload schema';
