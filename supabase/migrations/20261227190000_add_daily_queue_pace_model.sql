create table if not exists public.bashig_trained_queue_trends (
  category text not null check (category in ('bachelor', 'masters')),
  milestone text not null check (milestone in ('pr', 'vfs_booking')),
  report_count integer not null check (report_count >= 0),
  first_report_date date not null,
  latest_report_date date not null,
  first_cutoff_date date not null,
  latest_cutoff_date date not null,
  cutoff_days_per_workday double precision not null
    check (cutoff_days_per_workday between 0.1 and 2),
  trained_at timestamptz not null default now(),
  primary key (category, milestone)
);

alter table public.bashig_trained_queue_trends enable row level security;
revoke all on table public.bashig_trained_queue_trends from public, anon, authenticated;
grant select, insert, update on table public.bashig_trained_queue_trends to service_role;

grant execute on function public.bashig_pr_cutoff_trend() to service_role;

create or replace function public.bashig_latest_trained_queue_trends()
returns table (
  category text,
  milestone text,
  report_count integer,
  first_report_date date,
  latest_report_date date,
  first_cutoff_date date,
  latest_cutoff_date date,
  cutoff_days_per_workday double precision,
  trained_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $function$
  select
    t.category,
    t.milestone,
    t.report_count,
    t.first_report_date,
    t.latest_report_date,
    t.first_cutoff_date,
    t.latest_cutoff_date,
    t.cutoff_days_per_workday,
    t.trained_at
  from public.bashig_trained_queue_trends t
  order by t.category, t.milestone;
$function$;

revoke all on function public.bashig_latest_trained_queue_trends() from public, anon, authenticated;
grant execute on function public.bashig_latest_trained_queue_trends() to anon;
