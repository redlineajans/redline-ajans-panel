-- Allow room_assistant role to view, create and edit PK events (and upload posters)
-- strictly for their assigned platforms in public.consultant_platforms.
-- Additive policies only: existing admin, consultant and host policies stay untouched.

drop policy if exists room_assistant_pk_events_select on public.pk_events;
create policy room_assistant_pk_events_select on public.pk_events
for select to authenticated using (
  public.current_profile_role() = 'room_assistant'
  and exists (
    select 1 from public.consultant_platforms cp
    where cp.user_id = auth.uid()
      and cp.platform_id = pk_events.platform_id
  )
);

drop policy if exists room_assistant_pk_events_insert on public.pk_events;
create policy room_assistant_pk_events_insert on public.pk_events
for insert to authenticated with check (
  public.current_profile_role() = 'room_assistant'
  and exists (
    select 1 from public.consultant_platforms cp
    where cp.user_id = auth.uid()
      and cp.platform_id = pk_events.platform_id
  )
);

drop policy if exists room_assistant_pk_events_update on public.pk_events;
create policy room_assistant_pk_events_update on public.pk_events
for update to authenticated using (
  public.current_profile_role() = 'room_assistant'
  and exists (
    select 1 from public.consultant_platforms cp
    where cp.user_id = auth.uid()
      and cp.platform_id = pk_events.platform_id
  )
) with check (
  public.current_profile_role() = 'room_assistant'
  and exists (
    select 1 from public.consultant_platforms cp
    where cp.user_id = auth.uid()
      and cp.platform_id = pk_events.platform_id
  )
);

-- Storage access for PK posters (bucket: pk-posters) for assigned room assistants.
drop policy if exists room_assistant_pk_posters_select on storage.objects;
create policy room_assistant_pk_posters_select on storage.objects
for select to authenticated using (
  bucket_id = 'pk-posters'
  and public.current_profile_role() = 'room_assistant'
  and exists (
    select 1 from public.pk_events pe
    join public.consultant_platforms cp on cp.platform_id = pe.platform_id
    where cp.user_id = auth.uid()
      and (storage.foldername(name))[1] = pe.id::text
  )
);

drop policy if exists room_assistant_pk_posters_insert on storage.objects;
create policy room_assistant_pk_posters_insert on storage.objects
for insert to authenticated with check (
  bucket_id = 'pk-posters'
  and public.current_profile_role() = 'room_assistant'
  and exists (
    select 1 from public.pk_events pe
    join public.consultant_platforms cp on cp.platform_id = pe.platform_id
    where cp.user_id = auth.uid()
      and (storage.foldername(name))[1] = pe.id::text
  )
);
