create table if not exists public.bashig_trained_forecasts (
  category text not null check (category in ('bachelor', 'masters')),
  milestone text not null check (
    milestone in ('pr', 'correction', 'vfs_booking', 'appointment')
  ),
  reference_submission_date date not null,
  intercept_calendar_days double precision not null,
  slope_calendar_days_per_year double precision not null,
  training_sample_count integer not null check (training_sample_count >= 0),
  holdout_mae double precision,
  baseline_mae double precision,
  use_model boolean not null default false,
  trained_at timestamptz not null default now(),
  primary key (category, milestone)
);

alter table public.bashig_trained_forecasts enable row level security;
revoke all on table public.bashig_trained_forecasts from public, anon, authenticated;
grant select, insert, update on table public.bashig_trained_forecasts to service_role;

create or replace function public.bashig_training_examples()
returns table (
  category text,
  csp_submission_date date,
  pr_delay_days integer,
  correction_delay_days integer,
  vfs_booking_delay_days integer,
  appointment_delay_days integer
)
language sql
stable
security definer
set search_path = ''
as $function$
  select
    a.category,
    a.csp_submission_date,
    case
      when a.pr_received_date >= a.csp_submission_date
        then a.pr_received_date - a.csp_submission_date
    end,
    case
      when a.correction_received_date >= a.csp_submission_date
        then a.correction_received_date - a.csp_submission_date
    end,
    case
      when a.vfs_slot_booked_date >= a.csp_submission_date
        then a.vfs_slot_booked_date - a.csp_submission_date
    end,
    case
      when a.vfs_appointment_date >= a.csp_submission_date
        then a.vfs_appointment_date - a.csp_submission_date
    end
  from private.bashig_applicants a

  union

  select
    s.category,
    s.csp_submission_date,
    case
      when s.visa_received_date >= s.csp_submission_date
        then s.visa_received_date - s.csp_submission_date
    end,
    case
      when s.update_status = 'correction_received'
        and s.created_at::date >= s.csp_submission_date
        then s.created_at::date - s.csp_submission_date
    end,
    case
      when s.update_status = 'vfs_slot_booked'
        and s.created_at::date >= s.csp_submission_date
        then s.created_at::date - s.csp_submission_date
    end,
    case
      when s.appointment_date >= s.csp_submission_date
        then s.appointment_date - s.csp_submission_date
    end
  from public.submissions s
  where s.category in ('bachelor', 'masters');
$function$;

revoke all on function public.bashig_training_examples() from public, anon, authenticated;
grant execute on function public.bashig_training_examples() to service_role;

create or replace function public.bashig_latest_trained_forecasts()
returns table (
  category text,
  milestone text,
  reference_submission_date date,
  intercept_calendar_days double precision,
  slope_calendar_days_per_year double precision,
  training_sample_count integer,
  holdout_mae double precision,
  baseline_mae double precision,
  use_model boolean,
  trained_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $function$
  select
    f.category,
    f.milestone,
    f.reference_submission_date,
    f.intercept_calendar_days,
    f.slope_calendar_days_per_year,
    f.training_sample_count,
    f.holdout_mae,
    f.baseline_mae,
    f.use_model,
    f.trained_at
  from public.bashig_trained_forecasts f
  order by f.category, f.milestone;
$function$;

revoke all on function public.bashig_latest_trained_forecasts() from public, anon, authenticated;
grant execute on function public.bashig_latest_trained_forecasts() to anon;
