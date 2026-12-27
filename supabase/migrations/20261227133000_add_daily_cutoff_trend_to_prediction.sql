create or replace function public.bashig_pr_cutoff_trend()
returns table (
  category text,
  snapshot_count bigint,
  first_report_date date,
  first_pr_cutoff date,
  latest_report_date date,
  latest_pr_cutoff date
)
language sql
stable
security definer
set search_path = ''
as $function$
  with daily_cutoffs as (
    select
      s.category,
      s.report_date,
      s.pr_payment_cutoff::date as pr_cutoff_date
    from private.bashig_cutoff_snapshots s
    where s.report_date >= current_date - 30
  ),
  trend as (
    select
      d.category,
      count(*)::bigint as observations,
      (array_agg(d.report_date order by d.report_date))[1] as first_report_date,
      (array_agg(d.pr_cutoff_date order by d.report_date))[1] as first_pr_cutoff,
      (array_agg(d.report_date order by d.report_date desc))[1] as latest_report_date,
      (array_agg(d.pr_cutoff_date order by d.report_date desc))[1] as latest_pr_cutoff
    from daily_cutoffs d
    group by d.category
  )
  select
    c.category,
    coalesce(t.observations, 0),
    t.first_report_date,
    t.first_pr_cutoff,
    t.latest_report_date,
    t.latest_pr_cutoff
  from (values ('bachelor'::text), ('masters'::text)) as c(category)
  left join trend t on t.category = c.category
  order by c.category;
$function$;

revoke all on function public.bashig_pr_cutoff_trend() from public, anon, authenticated;
grant execute on function public.bashig_pr_cutoff_trend() to anon;
