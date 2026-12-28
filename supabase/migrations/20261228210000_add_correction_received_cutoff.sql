alter table private.bashig_cutoff_snapshots
  add column if not exists correction_received_cutoff timestamp without time zone;

drop function if exists public.bashig_public_totals();

create function public.bashig_public_totals()
returns table (
  category text,
  report_date date,
  pr_payment_cutoff timestamp without time zone,
  slot_booked_payment_cutoff timestamp without time zone,
  correction_received_cutoff timestamp without time zone,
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
      s.category, s.report_date, s.pr_payment_cutoff,
      s.slot_booked_payment_cutoff, s.correction_received_cutoff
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
  ),
  latest_activity as (
    select max(a.created_at at time zone 'Asia/Dhaka')::date as report_date
    from private.bashig_applicants a
  )
  select
    c.category,
    coalesce(activity.report_date, cutoff.report_date),
    cutoff.pr_payment_cutoff,
    cutoff.slot_booked_payment_cutoff,
    cutoff.correction_received_cutoff,
    coalesce(t.applicant_count, 0),
    coalesce(t.pr_received_count, 0),
    coalesce(t.correction_received_count, 0),
    coalesce(t.vfs_slot_booked_count, 0)
  from (values ('bachelor'::text), ('masters'::text)) as c(category)
  left join latest_cutoff cutoff on cutoff.category = c.category
  left join applicant_totals t on t.category = c.category
  cross join latest_activity activity
  order by c.category;
$function$;

revoke all on function public.bashig_public_totals() from public, anon, authenticated;
grant execute on function public.bashig_public_totals() to anon;
