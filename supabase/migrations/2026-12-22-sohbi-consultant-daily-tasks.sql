-- Sohbi consultant daily checklist and optional event / room-gift reporting.
create table if not exists public.consultant_daily_tasks (
  id uuid primary key default gen_random_uuid(),
  platform_id uuid not null references public.platforms(id) on delete restrict,
  task_date date not null,
  entered_by uuid not null references public.profiles(id) on delete restrict,
  entered_by_name text not null default '',
  completed_tasks jsonb not null default '[]'::jsonb
    check (jsonb_typeof(completed_tasks)='array'),
  event_status text check (event_status is null or event_status in ('yes','no')),
  event_note text check (event_note is null or length(event_note)<=1000),
  room_gift_points numeric(16,2) check (room_gift_points is null or room_gift_points>=0),
  new_signups text check (new_signups is null or length(new_signups)<=1500),
  active_publishers text check (active_publishers is null or length(active_publishers)<=1500),
  voice_calls text check (voice_calls is null or length(voice_calls)<=1500),
  bonus_withdrawals text check (bonus_withdrawals is null or length(bonus_withdrawals)<=1500),
  first_withdrawals text check (first_withdrawals is null or length(first_withdrawals)<=1500),
  group_actions text check (group_actions is null or length(group_actions)<=1500),
  management_support text check (management_support is null or length(management_support)<=1500),
  tomorrow_followups text check (tomorrow_followups is null or length(tomorrow_followups)<=1500),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (entered_by,platform_id,task_date)
);

create index if not exists consultant_daily_tasks_platform_date_idx
  on public.consultant_daily_tasks(platform_id,task_date desc);
create index if not exists consultant_daily_tasks_author_date_idx
  on public.consultant_daily_tasks(entered_by,task_date desc);

alter table public.consultant_daily_tasks enable row level security;
revoke all on public.consultant_daily_tasks from anon,authenticated;
grant select,insert,update,delete on public.consultant_daily_tasks to authenticated;

drop policy if exists consultant_daily_tasks_read_scope on public.consultant_daily_tasks;
create policy consultant_daily_tasks_read_scope on public.consultant_daily_tasks
for select to authenticated using (
  public.is_admin()
  or (
    public.current_profile_role()='consultant'
    and entered_by=auth.uid()
    and exists (
      select 1 from public.consultant_platforms cp
      join public.platforms p on p.id=cp.platform_id
      where cp.user_id=auth.uid()
        and cp.platform_id=consultant_daily_tasks.platform_id
        and lower(p.name) like '%sohbi%'
    )
  )
);

drop policy if exists consultant_daily_tasks_insert_scope on public.consultant_daily_tasks;
create policy consultant_daily_tasks_insert_scope on public.consultant_daily_tasks
for insert to authenticated with check (
  public.is_admin()
  or (
    public.current_profile_role()='consultant'
    and entered_by=auth.uid()
    and exists (
      select 1 from public.consultant_platforms cp
      join public.platforms p on p.id=cp.platform_id
      where cp.user_id=auth.uid()
        and cp.platform_id=consultant_daily_tasks.platform_id
        and lower(p.name) like '%sohbi%'
    )
  )
);

drop policy if exists consultant_daily_tasks_update_scope on public.consultant_daily_tasks;
create policy consultant_daily_tasks_update_scope on public.consultant_daily_tasks
for update to authenticated using (
  public.is_admin()
  or (
    public.current_profile_role()='consultant'
    and entered_by=auth.uid()
    and exists (
      select 1 from public.consultant_platforms cp
      join public.platforms p on p.id=cp.platform_id
      where cp.user_id=auth.uid()
        and cp.platform_id=consultant_daily_tasks.platform_id
        and lower(p.name) like '%sohbi%'
    )
  )
) with check (
  public.is_admin()
  or (
    public.current_profile_role()='consultant'
    and entered_by=auth.uid()
    and exists (
      select 1 from public.consultant_platforms cp
      join public.platforms p on p.id=cp.platform_id
      where cp.user_id=auth.uid()
        and cp.platform_id=consultant_daily_tasks.platform_id
        and lower(p.name) like '%sohbi%'
    )
  )
);

drop policy if exists consultant_daily_tasks_delete_admin_only on public.consultant_daily_tasks;
create policy consultant_daily_tasks_delete_admin_only on public.consultant_daily_tasks
for delete to authenticated using (public.is_admin());

create or replace function public.prepare_consultant_daily_task()
returns trigger language plpgsql security definer set search_path=public,pg_temp
as $$
declare
  author public.profiles%rowtype;
  app_name text;
begin
  select * into author from public.profiles where id=new.entered_by;
  if not found then raise exception 'Danışman hesabı bulunamadı.'; end if;
  select name into app_name from public.platforms where id=new.platform_id;
  if app_name is null or lower(app_name) not like '%sohbi%' then
    raise exception 'Bu görev programı yalnızca Sohbi uygulamasında kullanılabilir.';
  end if;
  if public.current_profile_role()='consultant' and author.role<>'consultant' then
    raise exception 'Bu kaydı yalnızca danışman hesabı girebilir.';
  end if;
  new.entered_by_name:=coalesce(nullif(btrim(author.display_name),''),author.full_name);
  new.updated_at:=now();
  return new;
end;
$$;
drop trigger if exists consultant_daily_task_prepare on public.consultant_daily_tasks;
create trigger consultant_daily_task_prepare before insert or update on public.consultant_daily_tasks
for each row execute function public.prepare_consultant_daily_task();

revoke all on function public.prepare_consultant_daily_task() from public,anon;

