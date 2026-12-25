create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table if not exists private.bashig_applicants (
  id bigint generated always as identity primary key,
  applicant_name text,
  category text not null check (category in ('bachelor', 'masters')),
  csp_submission_date date not null,
  pr_received_date date,
  correction_received_date date,
  vfs_slot_booked_date date,
  vfs_appointment_date date,
  created_at timestamptz not null default now()
);

alter table private.bashig_applicants enable row level security;
revoke all on table private.bashig_applicants from public, anon, authenticated;

create table if not exists private.bashig_cutoff_snapshots (
  id bigint generated always as identity primary key,
  report_date date not null,
  category text not null check (category in ('bachelor', 'masters')),
  pr_payment_cutoff timestamp without time zone not null,
  unique (report_date, category)
);

alter table private.bashig_cutoff_snapshots enable row level security;
revoke all on table private.bashig_cutoff_snapshots from public, anon, authenticated;

insert into private.bashig_cutoff_snapshots
  (report_date, category, pr_payment_cutoff)
values
  (date '2026-12-25', 'bachelor', timestamp '2026-11-24 23:33:00'),
  (date '2026-12-25', 'masters', timestamp '2026-11-24 23:33:00')
on conflict (report_date, category)
do update set pr_payment_cutoff = excluded.pr_payment_cutoff;

create or replace function public.bashig_public_totals()
returns table (
  category text,
  report_date date,
  pr_payment_cutoff timestamp without time zone,
  applicant_count bigint,
  pr_received_count bigint,
  correction_received_count bigint,
  vfs_slot_booked_count bigint
)
language sql
stable
security definer
set search_path = ''
as $function$
  with latest_cutoff as (
    select distinct on (s.category)
      s.category, s.report_date, s.pr_payment_cutoff
    from private.bashig_cutoff_snapshots s
    order by s.category, s.report_date desc, s.id desc
  ),
  applicant_totals as (
    select
      a.category,
      count(*)::bigint as applicant_count,
      count(*) filter (where a.pr_received_date is not null)::bigint as pr_received_count,
      count(*) filter (where a.correction_received_date is not null)::bigint as correction_received_count,
      count(*) filter (where a.vfs_slot_booked_date is not null)::bigint as vfs_slot_booked_count
    from private.bashig_applicants a
    group by a.category
  )
  select
    c.category,
    l.report_date,
    l.pr_payment_cutoff,
    coalesce(t.applicant_count, 0),
    coalesce(t.pr_received_count, 0),
    coalesce(t.correction_received_count, 0),
    coalesce(t.vfs_slot_booked_count, 0)
  from (values ('bachelor'::text), ('masters'::text)) as c(category)
  left join latest_cutoff l on l.category = c.category
  left join applicant_totals t on t.category = c.category
  order by c.category;
$function$;

revoke all on function public.bashig_public_totals() from public, anon, authenticated;
grant execute on function public.bashig_public_totals() to anon;

revoke all on table
  public.submissions,
  public.daily_log,
  public.appointment_wait_samples,
  public.wall_names,
  public.live_totals,
  public.correction_totals,
  public.visa_timing_summary
from public, anon, authenticated;
