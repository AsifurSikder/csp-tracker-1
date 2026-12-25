create or replace function public.bashig_forecast_stats()
returns table (
  category text,
  pr_samples bigint,
  pr_p25_days double precision,
  pr_median_days double precision,
  pr_p75_days double precision,
  vfs_book_samples bigint,
  vfs_book_p25_days double precision,
  vfs_book_median_days double precision,
  vfs_book_p75_days double precision,
  appointment_samples bigint,
  appointment_p25_days double precision,
  appointment_median_days double precision,
  appointment_p75_days double precision
)
language sql
stable
security definer
set search_path = ''
as $function$
  with metrics as (
    select
      a.category,
      count(*) filter (
        where a.pr_received_date >= a.csp_submission_date
      )::bigint as pr_count,
      percentile_cont(0.25) within group (
        order by (a.pr_received_date - a.csp_submission_date)::double precision
      ) filter (where a.pr_received_date >= a.csp_submission_date) as pr_p25,
      percentile_cont(0.5) within group (
        order by (a.pr_received_date - a.csp_submission_date)::double precision
      ) filter (where a.pr_received_date >= a.csp_submission_date) as pr_median,
      percentile_cont(0.75) within group (
        order by (a.pr_received_date - a.csp_submission_date)::double precision
      ) filter (where a.pr_received_date >= a.csp_submission_date) as pr_p75,
      count(*) filter (
        where a.vfs_slot_booked_date >= a.csp_submission_date
      )::bigint as vfs_count,
      percentile_cont(0.25) within group (
        order by (a.vfs_slot_booked_date - a.csp_submission_date)::double precision
      ) filter (where a.vfs_slot_booked_date >= a.csp_submission_date) as vfs_p25,
      percentile_cont(0.5) within group (
        order by (a.vfs_slot_booked_date - a.csp_submission_date)::double precision
      ) filter (where a.vfs_slot_booked_date >= a.csp_submission_date) as vfs_median,
      percentile_cont(0.75) within group (
        order by (a.vfs_slot_booked_date - a.csp_submission_date)::double precision
      ) filter (where a.vfs_slot_booked_date >= a.csp_submission_date) as vfs_p75,
      count(*) filter (
        where a.vfs_appointment_date >= a.csp_submission_date
      )::bigint as appointment_count,
      percentile_cont(0.25) within group (
        order by (a.vfs_appointment_date - a.csp_submission_date)::double precision
      ) filter (where a.vfs_appointment_date >= a.csp_submission_date) as appointment_p25,
      percentile_cont(0.5) within group (
        order by (a.vfs_appointment_date - a.csp_submission_date)::double precision
      ) filter (where a.vfs_appointment_date >= a.csp_submission_date) as appointment_median,
      percentile_cont(0.75) within group (
        order by (a.vfs_appointment_date - a.csp_submission_date)::double precision
      ) filter (where a.vfs_appointment_date >= a.csp_submission_date) as appointment_p75
    from private.bashig_applicants a
    group by a.category
  )
  select
    c.category,
    case when m.pr_count >= 5 then m.pr_count else 0 end,
    case when m.pr_count >= 5 then m.pr_p25 end,
    case when m.pr_count >= 5 then m.pr_median end,
    case when m.pr_count >= 5 then m.pr_p75 end,
    case when m.vfs_count >= 5 then m.vfs_count else 0 end,
    case when m.vfs_count >= 5 then m.vfs_p25 end,
    case when m.vfs_count >= 5 then m.vfs_median end,
    case when m.vfs_count >= 5 then m.vfs_p75 end,
    case when m.appointment_count >= 5 then m.appointment_count else 0 end,
    case when m.appointment_count >= 5 then m.appointment_p25 end,
    case when m.appointment_count >= 5 then m.appointment_median end,
    case when m.appointment_count >= 5 then m.appointment_p75 end
  from (values ('bachelor'::text), ('masters'::text)) as c(category)
  left join metrics m on m.category = c.category
  order by c.category;
$function$;

revoke all on function public.bashig_forecast_stats() from public, anon, authenticated;
grant execute on function public.bashig_forecast_stats() to anon;
