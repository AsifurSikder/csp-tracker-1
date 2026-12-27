create or replace function public.bashig_correction_forecast_stats()
returns table (
  category text,
  correction_samples bigint,
  correction_p25_days double precision,
  correction_median_days double precision,
  correction_p75_days double precision
)
language sql
stable
security definer
set search_path = ''
as $function$
  with correction_metrics as (
    select
      a.category,
      count(*) filter (
        where a.correction_received_date >= a.csp_submission_date
      )::bigint as sample_count,
      percentile_cont(0.25) within group (
        order by (a.correction_received_date - a.csp_submission_date)::double precision
      ) filter (where a.correction_received_date >= a.csp_submission_date) as p25_days,
      percentile_cont(0.5) within group (
        order by (a.correction_received_date - a.csp_submission_date)::double precision
      ) filter (where a.correction_received_date >= a.csp_submission_date) as median_days,
      percentile_cont(0.75) within group (
        order by (a.correction_received_date - a.csp_submission_date)::double precision
      ) filter (where a.correction_received_date >= a.csp_submission_date) as p75_days
    from private.bashig_applicants a
    group by a.category
  )
  select
    c.category,
    case when m.sample_count >= 5 then m.sample_count else 0 end,
    case when m.sample_count >= 5 then m.p25_days end,
    case when m.sample_count >= 5 then m.median_days end,
    case when m.sample_count >= 5 then m.p75_days end
  from (values ('bachelor'::text), ('masters'::text)) as c(category)
  left join correction_metrics m on m.category = c.category
  order by c.category;
$function$;

revoke all on function public.bashig_correction_forecast_stats() from public, anon, authenticated;
grant execute on function public.bashig_correction_forecast_stats() to anon;

drop function if exists public.bashig_pr_cutoff_trend();

create function public.bashig_pr_cutoff_trend()
returns table (
  category text,
  pr_snapshot_count bigint,
  first_pr_report_date date,
  first_pr_cutoff date,
  latest_pr_report_date date,
  latest_pr_cutoff date,
  slot_snapshot_count bigint,
  first_slot_report_date date,
  first_slot_csp_cutoff date,
  latest_slot_report_date date,
  latest_slot_csp_low_date date,
  latest_slot_csp_cutoff date,
  latest_community_report_date date,
  latest_slots_reported integer,
  latest_pr_pending integer,
  latest_slots_completed integer
)
language sql
stable
security definer
set search_path = ''
as $function$
  with pr_daily as (
    select
      s.category,
      s.report_date,
      s.pr_payment_cutoff::date as cutoff_date
    from private.bashig_cutoff_snapshots s
    where s.report_date >= current_date - 30
  ),
  pr_trend as (
    select
      p.category,
      count(*)::bigint as snapshot_count,
      (array_agg(p.report_date order by p.report_date))[1] as first_report_date,
      (array_agg(p.cutoff_date order by p.report_date))[1] as first_cutoff,
      (array_agg(p.report_date order by p.report_date desc))[1] as latest_report_date,
      (array_agg(p.cutoff_date order by p.report_date desc))[1] as latest_cutoff
    from pr_daily p
    group by p.category
  ),
  slot_daily as (
    select
      s.category,
      s.report_date,
      s.slot_csp_low_date,
      s.slot_csp_high_date,
      s.slot_completed
    from private.bashig_community_snapshots s
    where s.report_date >= current_date - 30
      and s.slot_csp_high_date is not null
  ),
  slot_trend as (
    select
      s.category,
      count(*)::bigint as snapshot_count,
      (array_agg(s.report_date order by s.report_date))[1] as first_report_date,
      (array_agg(s.slot_csp_high_date order by s.report_date))[1] as first_cutoff,
      (array_agg(s.report_date order by s.report_date desc))[1] as latest_report_date,
      (array_agg(s.slot_csp_low_date order by s.report_date desc))[1] as latest_low_date,
      (array_agg(s.slot_csp_high_date order by s.report_date desc))[1] as latest_cutoff
    from slot_daily s
    group by s.category
  ),
  latest_community as (
    select distinct on (s.category)
      s.category,
      s.report_date,
      s.slot_booked_today,
      s.pr_pending,
      s.slot_completed
    from private.bashig_community_snapshots s
    order by s.category, s.report_date desc
  )
  select
    c.category,
    coalesce(p.snapshot_count, 0),
    p.first_report_date,
    p.first_cutoff,
    p.latest_report_date,
    p.latest_cutoff,
    coalesce(st.snapshot_count, 0),
    st.first_report_date,
    st.first_cutoff,
    st.latest_report_date,
    st.latest_low_date,
    st.latest_cutoff,
    lc.report_date,
    lc.slot_booked_today,
    lc.pr_pending,
    lc.slot_completed
  from (values ('bachelor'::text), ('masters'::text)) as c(category)
  left join pr_trend p on p.category = c.category
  left join slot_trend st on st.category = c.category
  left join latest_community lc on lc.category = c.category;
$function$;

revoke all on function public.bashig_pr_cutoff_trend() from public, anon, authenticated;
grant execute on function public.bashig_pr_cutoff_trend() to anon;
