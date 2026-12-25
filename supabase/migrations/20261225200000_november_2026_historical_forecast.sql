create table if not exists private.bashig_historical_windows (
  category text primary key check (category in ('bachelor', 'masters')),
  source_label text not null,
  pr_low_days double precision not null,
  pr_median_days double precision not null,
  pr_high_days double precision not null,
  vfs_low_days double precision not null,
  vfs_median_days double precision not null,
  vfs_high_days double precision not null
);

alter table private.bashig_historical_windows enable row level security;
revoke all on table private.bashig_historical_windows from public, anon, authenticated;

insert into private.bashig_historical_windows (
  category,
  source_label,
  pr_low_days,
  pr_median_days,
  pr_high_days,
  vfs_low_days,
  vfs_median_days,
  vfs_high_days
) values
  ('bachelor', 'November 2026 Bashig report', 29, 29.5, 30, 29, 29.5, 30),
  ('masters', 'November 2026 Bashig report', 30, 33, 36, 30, 33, 36)
on conflict (category) do update set
  source_label = excluded.source_label,
  pr_low_days = excluded.pr_low_days,
  pr_median_days = excluded.pr_median_days,
  pr_high_days = excluded.pr_high_days,
  vfs_low_days = excluded.vfs_low_days,
  vfs_median_days = excluded.vfs_median_days,
  vfs_high_days = excluded.vfs_high_days;

drop function if exists public.bashig_forecast_stats();

create function public.bashig_forecast_stats()
returns table (
  category text,
  pr_samples bigint,
  pr_p25_days double precision,
  pr_median_days double precision,
  pr_p75_days double precision,
  pr_source text,
  vfs_book_samples bigint,
  vfs_book_p25_days double precision,
  vfs_book_median_days double precision,
  vfs_book_p75_days double precision,
  vfs_book_source text,
  appointment_samples bigint,
  appointment_p25_days double precision,
  appointment_median_days double precision,
  appointment_p75_days double precision,
  appointment_source text
)
language sql
stable
security definer
set search_path = ''
as $function$
  with live_metrics as (
    select
      a.category,
      count(*) filter (where a.pr_received_date >= a.csp_submission_date)::bigint as pr_count,
      percentile_cont(0.25) within group (
        order by (a.pr_received_date - a.csp_submission_date)::double precision
      ) filter (where a.pr_received_date >= a.csp_submission_date) as pr_p25,
      percentile_cont(0.5) within group (
        order by (a.pr_received_date - a.csp_submission_date)::double precision
      ) filter (where a.pr_received_date >= a.csp_submission_date) as pr_median,
      percentile_cont(0.75) within group (
        order by (a.pr_received_date - a.csp_submission_date)::double precision
      ) filter (where a.pr_received_date >= a.csp_submission_date) as pr_p75,
      count(*) filter (where a.vfs_slot_booked_date >= a.csp_submission_date)::bigint as vfs_count,
      percentile_cont(0.25) within group (
        order by (a.vfs_slot_booked_date - a.csp_submission_date)::double precision
      ) filter (where a.vfs_slot_booked_date >= a.csp_submission_date) as vfs_p25,
      percentile_cont(0.5) within group (
        order by (a.vfs_slot_booked_date - a.csp_submission_date)::double precision
      ) filter (where a.vfs_slot_booked_date >= a.csp_submission_date) as vfs_median,
      percentile_cont(0.75) within group (
        order by (a.vfs_slot_booked_date - a.csp_submission_date)::double precision
      ) filter (where a.vfs_slot_booked_date >= a.csp_submission_date) as vfs_p75,
      count(*) filter (where a.vfs_appointment_date >= a.csp_submission_date)::bigint as appointment_count,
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
    case
      when m.pr_count >= 5 then m.pr_p25
      else h.pr_low_days
    end,
    case
      when m.pr_count >= 5 then m.pr_median
      else h.pr_median_days
    end,
    case
      when m.pr_count >= 5 then m.pr_p75
      else h.pr_high_days
    end,
    case
      when m.pr_count >= 5 then 'Live private reports'
      else h.source_label
    end,
    case when m.vfs_count >= 5 then m.vfs_count else 0 end,
    case
      when m.vfs_count >= 5 then m.vfs_p25
      else h.vfs_low_days
    end,
    case
      when m.vfs_count >= 5 then m.vfs_median
      else h.vfs_median_days
    end,
    case
      when m.vfs_count >= 5 then m.vfs_p75
      else h.vfs_high_days
    end,
    case
      when m.vfs_count >= 5 then 'Live private reports'
      else h.source_label
    end,
    case when m.appointment_count >= 5 then m.appointment_count else 0 end,
    case when m.appointment_count >= 5 then m.appointment_p25 end,
    case when m.appointment_count >= 5 then m.appointment_median end,
    case when m.appointment_count >= 5 then m.appointment_p75 end,
    case
      when m.appointment_count >= 5 then 'Live private reports'
      else 'Live private reports needed'
    end
  from (values ('bachelor'::text), ('masters'::text)) as c(category)
  left join live_metrics m on m.category = c.category
  left join private.bashig_historical_windows h on h.category = c.category
  order by c.category;
$function$;

revoke all on function public.bashig_forecast_stats() from public, anon, authenticated;
grant execute on function public.bashig_forecast_stats() to anon;
