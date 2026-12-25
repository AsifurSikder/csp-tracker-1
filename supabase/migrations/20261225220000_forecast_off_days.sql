create table if not exists private.bashig_forecast_off_days (
  off_day date primary key,
  reason text not null
);

alter table private.bashig_forecast_off_days enable row level security;
revoke all on table private.bashig_forecast_off_days from public, anon, authenticated;

insert into private.bashig_forecast_off_days (off_day, reason) values
  (date '2026-12-25', 'Christmas Day'),
  (date '2026-12-26', 'Consecutive Christmas holiday'),
  (date '2027-01-01', 'New Year Day')
on conflict (off_day) do update set reason = excluded.reason;

create or replace function public.bashig_forecast_off_days()
returns table (
  off_day date,
  reason text
)
language sql
stable
security definer
set search_path = ''
as $function$
  select d.off_day, d.reason
  from private.bashig_forecast_off_days d
  order by d.off_day;
$function$;

revoke all on function public.bashig_forecast_off_days() from public, anon, authenticated;
grant execute on function public.bashig_forecast_off_days() to anon;
