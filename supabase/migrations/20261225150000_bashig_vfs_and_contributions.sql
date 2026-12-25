alter table private.bashig_applicants
  add column if not exists show_name boolean not null default false,
  add column if not exists approved boolean not null default false;

alter table private.bashig_cutoff_snapshots
  add column if not exists slot_booked_payment_cutoff timestamp without time zone;

update private.bashig_cutoff_snapshots
set slot_booked_payment_cutoff = timestamp '2026-11-24 19:35:00'
where report_date = date '2026-12-25'
  and category in ('bachelor', 'masters');

drop function if exists public.bashig_public_totals();

create function public.bashig_public_totals()
returns table (
  category text,
  report_date date,
  pr_payment_cutoff timestamp without time zone,
  slot_booked_payment_cutoff timestamp without time zone,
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
      s.category, s.report_date, s.pr_payment_cutoff, s.slot_booked_payment_cutoff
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
    l.slot_booked_payment_cutoff,
    coalesce(t.applicant_count, 0),
    coalesce(t.pr_received_count, 0),
    coalesce(t.correction_received_count, 0),
    coalesce(t.vfs_slot_booked_count, 0)
  from (values ('bachelor'::text), ('masters'::text)) as c(category)
  left join latest_cutoff l on l.category = c.category
  left join applicant_totals t on t.category = c.category
  order by c.category;
$function$;

create or replace function public.bashig_submit_update(
  p_applicant_name text,
  p_show_name boolean,
  p_category text,
  p_csp_submission_date date,
  p_pr_received_date date,
  p_correction_received_date date,
  p_vfs_slot_booked_date date,
  p_vfs_appointment_date date
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  cleaned_name text := nullif(pg_catalog.btrim(p_applicant_name), '');
begin
  if p_category not in ('bachelor', 'masters') then
    raise exception 'Choose a valid applicant category.';
  end if;
  if p_csp_submission_date is null or p_csp_submission_date > current_date then
    raise exception 'Enter a valid CSP submission date.';
  end if;
  if p_show_name is null then
    raise exception 'Choose whether your name may be shown.';
  end if;
  if p_show_name and cleaned_name is null then
    raise exception 'A name is required when requesting wall credit.';
  end if;
  if pg_catalog.length(cleaned_name) > 60 then
    raise exception 'Name must be 60 characters or fewer.';
  end if;

  insert into private.bashig_applicants (
    applicant_name,
    show_name,
    approved,
    category,
    csp_submission_date,
    pr_received_date,
    correction_received_date,
    vfs_slot_booked_date,
    vfs_appointment_date
  ) values (
    cleaned_name,
    p_show_name,
    false,
    p_category,
    p_csp_submission_date,
    p_pr_received_date,
    p_correction_received_date,
    p_vfs_slot_booked_date,
    p_vfs_appointment_date
  );
end;
$function$;

create or replace function public.bashig_public_wall_names()
returns table (display_name text)
language sql
stable
security definer
set search_path = ''
as $function$
  select a.applicant_name
  from private.bashig_applicants a
  where a.show_name
    and a.approved
    and a.applicant_name is not null
  order by a.created_at;
$function$;

revoke all on function public.bashig_public_totals() from public, anon, authenticated;
grant execute on function public.bashig_public_totals() to anon;

revoke all on function public.bashig_submit_update(text, boolean, text, date, date, date, date, date)
  from public, anon, authenticated;
grant execute on function public.bashig_submit_update(text, boolean, text, date, date, date, date, date)
  to anon;

revoke all on function public.bashig_public_wall_names() from public, anon, authenticated;
grant execute on function public.bashig_public_wall_names() to anon;
