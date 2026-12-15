-- Allocate a partial employee debt payment to the oldest open periods.
create or replace function public.record_employee_debt_payment(
  p_employee_id uuid,
  p_amount numeric,
  p_currency text,
  p_paid_on date,
  p_note text default null
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_employee public.employee_payees%rowtype;
  v_cycle public.employee_payment_cycles%rowtype;
  v_paid numeric(14,2);
  v_remaining numeric(14,2);
  v_open_total numeric(14,2) := 0;
  v_to_allocate numeric(14,2);
  v_allocation numeric(14,2);
  v_finance_id uuid;
  v_payment_id uuid;
  v_allocations integer := 0;
begin
  if not public.is_admin() then
    raise exception 'Yalnızca yönetici ödeme girişi yapabilir.' using errcode='42501';
  end if;
  if p_amount is null or p_amount <= 0 or p_currency not in ('TRY','USD') or p_paid_on is null then
    raise exception 'Ödeme tutarı, tarihi veya para birimi geçersiz.' using errcode='22023';
  end if;

  -- Serialize debt allocations for this employee.
  select * into v_employee from public.employee_payees where id=p_employee_id for update;
  if not found then raise exception 'Çalışan kaydı bulunamadı.' using errcode='P0002'; end if;

  -- Lock eligible cycles, then total their current unpaid balances.
  for v_cycle in
    select * from public.employee_payment_cycles
    where employee_id=p_employee_id and currency=p_currency
    order by period_end asc, period_start asc, created_at asc
    for update
  loop
    select coalesce(sum(amount),0)::numeric(14,2) into v_paid
    from public.employee_payments where cycle_id=v_cycle.id;
    v_open_total := v_open_total + greatest(0, v_cycle.amount_due-v_paid);
  end loop;

  if v_open_total <= 0 then raise exception 'Bu para biriminde açık dönem borcu bulunmuyor.' using errcode='22023'; end if;
  if round(p_amount,2) > v_open_total then raise exception 'Ödeme açık borç toplamını aşamaz (%).', v_open_total using errcode='22023'; end if;
  v_to_allocate := round(p_amount,2);

  for v_cycle in
    select * from public.employee_payment_cycles
    where employee_id=p_employee_id and currency=p_currency
    order by period_end asc, period_start asc, created_at asc
    for update
  loop
    exit when v_to_allocate <= 0;
    select coalesce(sum(amount),0)::numeric(14,2) into v_paid
    from public.employee_payments where cycle_id=v_cycle.id;
    v_remaining := greatest(0, v_cycle.amount_due-v_paid);
    if v_remaining <= 0 then continue; end if;
    v_allocation := least(v_remaining,v_to_allocate);

    insert into public.financial_entries(entry_type,category,description,amount,currency,occurred_on,platform_id,entered_by)
    values('expense','Çalışan ödemesi',v_employee.full_name || ' · Açık borç ödemesi (' ||
      case when v_cycle.period_type='weekly' then 'Haftalık' else 'Aylık' end || ' · ' ||
      v_cycle.period_start::text || ' – ' || v_cycle.period_end::text || ')',
      v_allocation,p_currency,p_paid_on,v_employee.platform_id,auth.uid())
    returning id into v_finance_id;

    insert into public.employee_payments(cycle_id,amount,paid_on,financial_entry_id,note,entered_by)
    values(v_cycle.id,v_allocation,p_paid_on,v_finance_id,nullif(btrim(p_note),''),auth.uid())
    returning id into v_payment_id;

    v_to_allocate := v_to_allocate-v_allocation;
    v_allocations := v_allocations+1;
  end loop;

  return jsonb_build_object('paid_amount',round(p_amount,2),'open_total_before',v_open_total,
    'open_total_after',greatest(0,v_open_total-round(p_amount,2)),'allocations',v_allocations,'currency',p_currency);
end;
$$;

revoke all on function public.record_employee_debt_payment(uuid,numeric,text,date,text) from public, anon;
grant execute on function public.record_employee_debt_payment(uuid,numeric,text,date,text) to authenticated;
