-- Keep consultant revenue out of performance_entries, which consultants can read for their own reports.
create table if not exists public.admin_performance_revenue (
  report_id uuid primary key references public.performance_entries(id) on delete cascade,
  platform_id uuid not null references public.platforms(id) on delete restrict,
  amount numeric(14,4) not null default 0 check (amount >= 0),
  currency text not null default 'USD' check (currency in ('USD','TRY')),
  updated_at timestamptz not null default now()
);

alter table public.admin_performance_revenue enable row level security;
revoke all on public.admin_performance_revenue from anon, authenticated;
grant select on public.admin_performance_revenue to authenticated;
drop policy if exists admin_performance_revenue_admin_only on public.admin_performance_revenue;
create policy admin_performance_revenue_admin_only on public.admin_performance_revenue
  for select to authenticated using (public.is_admin());

create or replace function public.save_private_performance_revenue(p_report_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_report public.performance_entries%rowtype;
  v_platform_name text;
  v_rate numeric;
begin
  select * into v_report from public.performance_entries where id = p_report_id;
  if not found then raise exception 'Performans raporu bulunamadı.'; end if;
  if v_report.report_type <> 'consultant' then raise exception 'Bu işlem yalnızca danışman raporları içindir.'; end if;
  if not public.is_admin() and v_report.user_id <> auth.uid() then
    raise exception 'Bu performans kaydını güncelleme yetkin yok.' using errcode = '42501';
  end if;

  select name into v_platform_name from public.platforms where id = v_report.platform_id;
  v_platform_name := lower(coalesce(v_platform_name, ''));
  v_rate := case
    when v_platform_name like '%tanchat%' or v_platform_name like '%tanstar%' then 50000
    when v_platform_name like '%linky%' then 5000
    when v_platform_name like '%timo%' then 20000
    when v_platform_name like '%layla%' or v_platform_name like '%nivi%' then 15500
    when v_platform_name like '%sohbi%' then 5000
    when v_platform_name like '%simi%' then 4000
    else null
  end;
  if v_rate is null then raise exception 'Bu uygulama için puan katsayısı tanımlı değil.'; end if;

  insert into public.admin_performance_revenue(report_id, platform_id, amount, currency, updated_at)
  values (v_report.id, v_report.platform_id, coalesce(v_report.quota_completed, 0)::numeric / v_rate, 'USD', now())
  on conflict (report_id) do update set
    platform_id = excluded.platform_id,
    amount = excluded.amount,
    currency = excluded.currency,
    updated_at = now();
end;
$$;

revoke all on function public.save_private_performance_revenue(uuid) from public, anon;
grant execute on function public.save_private_performance_revenue(uuid) to authenticated;

-- Calculate existing consultant reports from their stored quota points and app rate.
insert into public.admin_performance_revenue(report_id, platform_id, amount, currency)
select pe.id,
       pe.platform_id,
       greatest(coalesce(pe.quota_completed, 0), 0)::numeric / rates.points_per_usd,
       'USD'
from public.performance_entries pe
join public.platforms p on p.id = pe.platform_id
cross join lateral (
  select case
    when lower(p.name) like '%tanchat%' or lower(p.name) like '%tanstar%' then 50000
    when lower(p.name) like '%linky%' then 5000
    when lower(p.name) like '%timo%' then 20000
    when lower(p.name) like '%layla%' or lower(p.name) like '%nivi%' then 15500
    when lower(p.name) like '%sohbi%' then 5000
    when lower(p.name) like '%simi%' then 4000
  end::numeric as points_per_usd
) rates
where pe.report_type = 'consultant'
  and pe.platform_id is not null
  and rates.points_per_usd is not null
on conflict (report_id) do update set
  platform_id = excluded.platform_id,
  amount = excluded.amount,
  currency = 'USD',
  updated_at = now();

update public.performance_entries
set revenue_contribution = 0, currency = 'USD'
where report_type = 'consultant';
