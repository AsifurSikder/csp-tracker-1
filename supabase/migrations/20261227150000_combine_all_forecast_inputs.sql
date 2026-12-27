create or replace function public.bashig_forecast_inputs()
returns table (
  category text,
  pr_samples bigint,
  pr_contributor_median_days double precision,
  pr_historical_median_days double precision,
  correction_samples bigint,
  correction_contributor_median_days double precision,
  vfs_fee_samples bigint,
  vfs_fee_contributor_median_days double precision,
  vfs_book_samples bigint,
  vfs_book_contributor_median_days double precision,
  vfs_book_historical_median_days double precision,
  appointment_samples bigint,
  appointment_contributor_median_days double precision,
  appointment_historical_median_days double precision
)
language sql
stable
security definer
set search_path = ''
as $function$
  with applicant_events as (
    select
      a.category,
      a.csp_submission_date,
      a.pr_received_date,
      a.correction_received_date,
      a.vfs_fee_submitted_at,
      a.vfs_slot_booked_date,
      a.vfs_appointment_date
    from private.bashig_applicants a

    union all

    select
      s.category,
      s.csp_submission_date,
      s.visa_received_date,
      null::date,
      null::timestamp without time zone,
      null::date,
      s.appointment_date
    from public.submissions s
    where s.category in ('bachelor', 'masters')
  ),
  live_metrics as (
    select
      a.category,
      count(*) filter (
        where a.pr_received_date >= a.csp_submission_date
      )::bigint as pr_count,
      percentile_cont(0.5) within group (
        order by (a.pr_received_date - a.csp_submission_date)::double precision
      ) filter (where a.pr_received_date >= a.csp_submission_date) as pr_median,
      count(*) filter (
        where a.correction_received_date >= a.csp_submission_date
      )::bigint as correction_count,
      percentile_cont(0.5) within group (
        order by (a.correction_received_date - a.csp_submission_date)::double precision
      ) filter (where a.correction_received_date >= a.csp_submission_date) as correction_median,
      count(*) filter (
        where a.vfs_fee_submitted_at::date >= a.csp_submission_date
      )::bigint as vfs_fee_count,
      percentile_cont(0.5) within group (
        order by (a.vfs_fee_submitted_at::date - a.csp_submission_date)::double precision
      ) filter (where a.vfs_fee_submitted_at::date >= a.csp_submission_date) as vfs_fee_median,
      count(*) filter (
        where a.vfs_slot_booked_date >= a.csp_submission_date
      )::bigint as vfs_book_count,
      percentile_cont(0.5) within group (
        order by (a.vfs_slot_booked_date - a.csp_submission_date)::double precision
      ) filter (where a.vfs_slot_booked_date >= a.csp_submission_date) as vfs_book_median,
      count(*) filter (
        where a.vfs_appointment_date >= a.csp_submission_date
      )::bigint as appointment_count,
      percentile_cont(0.5) within group (
        order by (a.vfs_appointment_date - a.csp_submission_date)::double precision
      ) filter (where a.vfs_appointment_date >= a.csp_submission_date) as appointment_median
    from applicant_events a
    group by a.category
  )
  select
    c.category,
    case when m.pr_count >= 5 then m.pr_count else 0 end,
    case when m.pr_count >= 5 then m.pr_median end,
    h.pr_median_days,
    case when m.correction_count >= 5 then m.correction_count else 0 end,
    case when m.correction_count >= 5 then m.correction_median end,
    case when m.vfs_fee_count >= 5 then m.vfs_fee_count else 0 end,
    case when m.vfs_fee_count >= 5 then m.vfs_fee_median end,
    case when m.vfs_book_count >= 5 then m.vfs_book_count else 0 end,
    case when m.vfs_book_count >= 5 then m.vfs_book_median end,
    h.vfs_median_days,
    case when m.appointment_count >= 5 then m.appointment_count else 0 end,
    case when m.appointment_count >= 5 then m.appointment_median end,
    h.appointment_median_days
  from (values ('bachelor'::text), ('masters'::text)) as c(category)
  left join live_metrics m on m.category = c.category
  left join private.bashig_historical_windows h on h.category = c.category
  order by c.category;
$function$;

revoke all on function public.bashig_forecast_inputs() from public, anon, authenticated;
grant execute on function public.bashig_forecast_inputs() to anon;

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
  latest_slots_completed integer,
  pr_daily_series jsonb,
  slot_daily_series jsonb
)
language sql
stable
security definer
set search_path = ''
as $function$
  with pr_sources as (
    select
      s.category,
      s.report_date,
      s.pr_payment_cutoff::date as cutoff_date,
      1 as source_priority
    from private.bashig_cutoff_snapshots s
    where s.report_date >= current_date - 30

    union all

    select
      s.category,
      s.report_date,
      s.pr_csp_cutoff,
      2 as source_priority
    from private.bashig_community_snapshots s
    where s.report_date >= current_date - 30
      and s.pr_csp_cutoff is not null
  ),
  pr_daily as (
    select distinct on (s.category, s.report_date)
      s.category,
      s.report_date,
      s.cutoff_date
    from pr_sources s
    order by s.category, s.report_date, s.source_priority
  ),
  pr_trend as (
    select
      p.category,
      count(*)::bigint as snapshot_count,
      (array_agg(p.report_date order by p.report_date))[1] as first_report_date,
      (array_agg(p.cutoff_date order by p.report_date))[1] as first_cutoff,
      (array_agg(p.report_date order by p.report_date desc))[1] as latest_report_date,
      (array_agg(p.cutoff_date order by p.report_date desc))[1] as latest_cutoff,
      jsonb_agg(
        jsonb_build_object(
          'report_date', p.report_date,
          'cutoff_date', p.cutoff_date,
          'pr_received_today', c.pr_received_today,
          'pr_pending', c.pr_pending
        )
        order by p.report_date
      ) as daily_series
    from pr_daily p
    left join private.bashig_community_snapshots c
      on c.category = p.category
      and c.report_date = p.report_date
    group by p.category
  ),
  slot_daily as (
    select
      s.category,
      s.report_date,
      s.slot_csp_low_date,
      s.slot_csp_high_date,
      s.slot_booked_today,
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
      (array_agg(s.slot_csp_high_date order by s.report_date desc))[1] as latest_cutoff,
      jsonb_agg(
        jsonb_build_object(
          'report_date', s.report_date,
          'low_date', s.slot_csp_low_date,
          'high_date', s.slot_csp_high_date,
          'slot_booked_today', s.slot_booked_today,
          'slot_completed', s.slot_completed
        )
        order by s.report_date
      ) as daily_series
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
    lc.slot_completed,
    coalesce(p.daily_series, '[]'::jsonb),
    coalesce(st.daily_series, '[]'::jsonb)
  from (values ('bachelor'::text), ('masters'::text)) as c(category)
  left join pr_trend p on p.category = c.category
  left join slot_trend st on st.category = c.category
  left join latest_community lc on lc.category = c.category
  order by c.category;
$function$;

revoke all on function public.bashig_pr_cutoff_trend() from public, anon, authenticated;
grant execute on function public.bashig_pr_cutoff_trend() to anon;
