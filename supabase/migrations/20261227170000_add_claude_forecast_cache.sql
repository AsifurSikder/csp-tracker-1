create table if not exists public.bashig_ai_forecasts (
  category text primary key check (category in ('bachelor', 'masters')),
  generated_at timestamptz not null,
  model text not null,
  pr_days integer check (pr_days between 0 and 730),
  correction_days integer check (correction_days between 0 and 730),
  vfs_booking_days integer check (vfs_booking_days between 0 and 730),
  appointment_days integer check (appointment_days between 0 and 730)
);

alter table public.bashig_ai_forecasts enable row level security;
revoke all on table public.bashig_ai_forecasts from public, anon, authenticated;
grant select, insert, update on table public.bashig_ai_forecasts to service_role;

create or replace function public.bashig_latest_ai_forecast()
returns table (
  category text,
  generated_at timestamptz,
  model text,
  pr_days integer,
  correction_days integer,
  vfs_booking_days integer,
  appointment_days integer
)
language sql
stable
security definer
set search_path = ''
as $function$
  select
    f.category,
    f.generated_at,
    f.model,
    f.pr_days,
    f.correction_days,
    f.vfs_booking_days,
    f.appointment_days
  from public.bashig_ai_forecasts f
  order by f.category;
$function$;

revoke all on function public.bashig_latest_ai_forecast() from public, anon, authenticated;
grant execute on function public.bashig_latest_ai_forecast() to anon;
