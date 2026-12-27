alter table private.bashig_applicants
  add column if not exists correction_description text,
  add column if not exists correction_ai_consent boolean not null default false;

drop function if exists public.bashig_submit_update(
  text,
  boolean,
  text,
  date,
  date,
  date,
  timestamp without time zone,
  date,
  date
);

create function public.bashig_submit_update(
  p_applicant_name text,
  p_show_name boolean,
  p_category text,
  p_csp_submission_date date,
  p_pr_received_date date,
  p_correction_received_date date,
  p_vfs_fee_submitted_at timestamp without time zone,
  p_vfs_slot_booked_date date,
  p_vfs_appointment_date date,
  p_correction_description text,
  p_correction_ai_consent boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  cleaned_name text := nullif(pg_catalog.btrim(p_applicant_name), '');
  cleaned_correction_description text := nullif(pg_catalog.btrim(p_correction_description), '');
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
    raise exception 'A name is required when requesting wall publication.';
  end if;
  if pg_catalog.length(cleaned_name) > 60 then
    raise exception 'Name must be 60 characters or fewer.';
  end if;
  if pg_catalog.length(cleaned_correction_description) > 500 then
    raise exception 'Correction description must be 500 characters or fewer.';
  end if;
  if p_correction_ai_consent is null then
    raise exception 'Choose whether the correction description may be used for an AI draft.';
  end if;
  if p_correction_ai_consent and cleaned_correction_description is null then
    raise exception 'Enter a correction description before opting in to AI use.';
  end if;
  if cleaned_correction_description is not null and p_correction_received_date is null then
    raise exception 'A correction date is required when including a correction description.';
  end if;

  insert into private.bashig_applicants (
    applicant_name,
    show_name,
    approved,
    category,
    csp_submission_date,
    pr_received_date,
    correction_received_date,
    correction_description,
    correction_ai_consent,
    vfs_fee_submitted_at,
    vfs_slot_booked_date,
    vfs_appointment_date
  ) values (
    cleaned_name,
    p_show_name,
    p_show_name,
    p_category,
    p_csp_submission_date,
    p_pr_received_date,
    p_correction_received_date,
    cleaned_correction_description,
    p_correction_ai_consent,
    p_vfs_fee_submitted_at,
    p_vfs_slot_booked_date,
    p_vfs_appointment_date
  );
end;
$function$;

revoke all on function public.bashig_submit_update(
  text,
  boolean,
  text,
  date,
  date,
  date,
  timestamp without time zone,
  date,
  date,
  text,
  boolean
) from public, anon, authenticated;
grant execute on function public.bashig_submit_update(
  text,
  boolean,
  text,
  date,
  date,
  date,
  timestamp without time zone,
  date,
  date,
  text,
  boolean
) to anon;
