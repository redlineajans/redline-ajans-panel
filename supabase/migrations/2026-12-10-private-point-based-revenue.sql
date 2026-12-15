-- Private admin-only gross ciro and agency earnings derived from weekly consultant quota points.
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
alter table public.admin_performance_revenue add column if not exists gross_points numeric(18,2) not null default 0;
alter table public.admin_performance_revenue add column if not exists gross_amount numeric(14,4) not null default 0;
alter table public.admin_performance_revenue add column if not exists commission_rate numeric(6,4);
alter table public.admin_performance_revenue add column if not exists paid_points numeric(18,2);
alter table public.admin_performance_revenue add column if not exists agency_amount numeric(14,4);

drop policy if exists admin_performance_revenue_admin_only on public.admin_performance_revenue;
create policy admin_performance_revenue_admin_only on public.admin_performance_revenue
  for select to authenticated using (public.is_admin());

create or replace function public._recalculate_private_app_week(p_platform_id uuid, p_period_start date)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text;
  v_points_per_usd numeric;
  v_rate numeric;
  v_week_points numeric;
  v_row record;
begin
  select lower(name) into v_name from public.platforms where id = p_platform_id;
  if v_name is null then raise exception 'Uygulama bulunamadı.'; end if;
  v_points_per_usd := case
    when v_name like '%tanchat%' or v_name like '%tanstar%' then 50000
    when v_name like '%linky%' then 5000
    when v_name like '%timo%' then 20000
    when v_name like '%layla%' or v_name like '%nivi%' then 15500
    when v_name like '%sohbi%' then 5000
    when v_name like '%simi%' then 4000
    else null
  end;
  if v_points_per_usd is null then raise exception 'Bu uygulamanın puan / USD katsayısı tanımlı değil.'; end if;

  select coalesce(sum(quota_completed),0)::numeric into v_week_points
  from public.performance_entries
  where report_type='consultant' and platform_id=p_platform_id and period_start=p_period_start;

  if v_name like '%tanchat%' or v_name like '%tanstar%' then
    v_rate := 1.0;
  elsif v_name like '%sohbi%' then
    v_rate := case
      when v_week_points >= 10000000 then 0.60
      when v_week_points >= 2500000 then 0.55
      when v_week_points >= 1250000 then 0.50
      when v_week_points >= 500000 then 0.45
      when v_week_points >= 250000 then 0.40
      when v_week_points >= 50000 then 0.30
      else 0
    end;
  elsif v_name like '%simi%' then
    select coalesce(sum(quota_completed),0)::numeric into v_week_points
    from public.performance_entries
    where report_type='consultant' and platform_id=p_platform_id and period_start=p_period_start-7;
    v_rate := case
      when v_week_points > 50000000 then 0.60
      when v_week_points > 10000000 then 0.55
      when v_week_points > 5000000 then 0.50
      when v_week_points > 1000000 then 0.45
      when v_week_points > 500000 then 0.40
      when v_week_points > 100000 then 0.35
      when v_week_points > 1000 then 0.30
      else 0
    end;
  elsif v_name like '%layla%' or v_name like '%nivi%' then
    v_rate := case
      when v_week_points >= 85000000 then 0.60
      when v_week_points >= 40500000 then 0.56
      when v_week_points >= 18900000 then 0.52
      when v_week_points >= 10000000 then 0.48
      when v_week_points >= 5000000 then 0.44
      else 0.40
    end;
  else
    v_rate := null;
  end if;

  for v_row in
    select id, greatest(coalesce(quota_completed,0),0)::numeric as points
    from public.performance_entries
    where report_type='consultant' and platform_id=p_platform_id and period_start=p_period_start
  loop
    insert into public.admin_performance_revenue
      (report_id,platform_id,amount,currency,gross_points,gross_amount,commission_rate,paid_points,agency_amount,updated_at)
    values
      (v_row.id,p_platform_id,v_row.points/v_points_per_usd,'USD',v_row.points,v_row.points/v_points_per_usd,v_rate,
       case when v_rate is null then null else round(v_row.points*v_rate,0) end,
       case when v_rate is null then null else round(v_row.points*v_rate,0)/v_points_per_usd end,now())
    on conflict (report_id) do update set
      platform_id=excluded.platform_id,
      amount=excluded.amount,
      currency='USD',
      gross_points=excluded.gross_points,
      gross_amount=excluded.gross_amount,
      commission_rate=excluded.commission_rate,
      paid_points=excluded.paid_points,
      agency_amount=excluded.agency_amount,
      updated_at=now();
  end loop;
end;
$$;

create or replace function public.recalculate_private_app_week_for_report(p_platform_id uuid, p_period_start date)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text;
begin
  if not public.is_admin() and not exists (
    select 1 from public.performance_entries
    where report_type='consultant' and user_id=auth.uid()
      and platform_id=p_platform_id and period_start=p_period_start
  ) then
    raise exception 'Bu haftanın raporlarını hesaplama yetkin yok.' using errcode='42501';
  end if;
  perform public._recalculate_private_app_week(p_platform_id,p_period_start);
  select lower(name) into v_name from public.platforms where id=p_platform_id;
  if v_name like '%simi%' then
    perform public._recalculate_private_app_week(p_platform_id,p_period_start+7);
  end if;
end;
$$;

revoke all on function public._recalculate_private_app_week(uuid,date) from public, anon, authenticated;
revoke all on function public.recalculate_private_app_week_for_report(uuid,date) from public, anon;
grant execute on function public.recalculate_private_app_week_for_report(uuid,date) to authenticated;
drop function if exists public.save_private_performance_revenue(uuid);

-- Backfill each existing consultant app/week group using the new policy rules.
do $$
declare v_group record;
begin
  for v_group in
    select distinct platform_id, period_start
    from public.performance_entries
    where report_type='consultant' and platform_id is not null
  loop
    perform public._recalculate_private_app_week(v_group.platform_id,v_group.period_start);
    if exists(select 1 from public.platforms where id=v_group.platform_id and lower(name) like '%simi%') then
      perform public._recalculate_private_app_week(v_group.platform_id,v_group.period_start+7);
    end if;
  end loop;
end;
$$;

-- Consultant sessions can read their own performance row, so never expose its ciro columns there.
update public.performance_entries set revenue_contribution=0,currency='USD' where report_type='consultant';
