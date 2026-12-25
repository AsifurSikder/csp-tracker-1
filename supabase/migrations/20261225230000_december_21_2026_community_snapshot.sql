create table if not exists private.bashig_community_snapshots (
  report_date date not null,
  category text not null check (category in ('bachelor', 'masters')),
  pr_received_today integer not null default 0,
  slot_booked_today integer not null default 0,
  pr_csp_cutoff date,
  slot_csp_low_date date,
  slot_csp_high_date date,
  pr_pending integer not null default 0,
  pr_submitted integer not null default 0,
  correction_submitted integer not null default 0,
  slot_completed integer not null default 0,
  primary key (report_date, category)
);

alter table private.bashig_community_snapshots enable row level security;
revoke all on table private.bashig_community_snapshots from public, anon, authenticated;

insert into private.bashig_community_snapshots (
  report_date,
  category,
  pr_received_today,
  slot_booked_today,
  pr_csp_cutoff,
  slot_csp_low_date,
  slot_csp_high_date,
  pr_pending,
  pr_submitted,
  correction_submitted,
  slot_completed
) values
  (
    date '2026-12-21',
    'bachelor',
    3,
    6,
    date '2026-11-23',
    date '2026-11-15',
    date '2026-11-20',
    55,
    27,
    6,
    19
  ),
  (
    date '2026-12-21',
    'masters',
    7,
    16,
    date '2026-11-23',
    date '2026-11-17',
    date '2026-11-23',
    126,
    80,
    6,
    36
  )
on conflict (report_date, category) do update set
  pr_received_today = excluded.pr_received_today,
  slot_booked_today = excluded.slot_booked_today,
  pr_csp_cutoff = excluded.pr_csp_cutoff,
  slot_csp_low_date = excluded.slot_csp_low_date,
  slot_csp_high_date = excluded.slot_csp_high_date,
  pr_pending = excluded.pr_pending,
  pr_submitted = excluded.pr_submitted,
  correction_submitted = excluded.correction_submitted,
  slot_completed = excluded.slot_completed;

create or replace function public.bashig_latest_community_snapshot()
returns table (
  report_date date,
  category text,
  pr_received_today integer,
  slot_booked_today integer,
  pr_csp_cutoff date,
  slot_csp_low_date date,
  slot_csp_high_date date,
  pr_pending integer,
  pr_submitted integer,
  correction_submitted integer,
  slot_completed integer
)
language sql
stable
security definer
set search_path = ''
as $function$
  select
    s.report_date,
    s.category,
    s.pr_received_today,
    s.slot_booked_today,
    s.pr_csp_cutoff,
    s.slot_csp_low_date,
    s.slot_csp_high_date,
    s.pr_pending,
    s.pr_submitted,
    s.correction_submitted,
    s.slot_completed
  from private.bashig_community_snapshots s
  where s.report_date = (
    select max(s2.report_date)
    from private.bashig_community_snapshots s2
  )
  order by s.category;
$function$;

revoke all on function public.bashig_latest_community_snapshot() from public, anon, authenticated;
grant execute on function public.bashig_latest_community_snapshot() to anon;

update private.bashig_historical_windows
set
  source_label = 'November–21 December 2026 reports',
  appointment_source = '20–21 December 2026 reports';
