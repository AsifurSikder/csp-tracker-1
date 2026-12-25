alter table private.bashig_applicants
  add column if not exists vfs_fee_submitted_at timestamp without time zone;

drop function if exists public.bashig_submit_update(text, boolean, text, date, date, date, date, date);

create function public.bashig_submit_update(
  p_applicant_name text,
  p_show_name boolean,
  p_category text,
  p_csp_submission_date date,
  p_pr_received_date date,
  p_correction_received_date date,
  p_vfs_fee_submitted_at timestamp without time zone,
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
    vfs_fee_submitted_at,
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
    p_vfs_fee_submitted_at,
    p_vfs_slot_booked_date,
    p_vfs_appointment_date
  );
end;
$function$;

revoke all on function public.bashig_submit_update(text, boolean, text, date, date, date, timestamp without time zone, date, date)
  from public, anon, authenticated;
grant execute on function public.bashig_submit_update(text, boolean, text, date, date, date, timestamp without time zone, date, date)
  to anon;
