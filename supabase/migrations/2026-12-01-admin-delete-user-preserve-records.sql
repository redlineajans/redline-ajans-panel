-- Admin user deletion while retaining historical business records.
begin;

alter table public.platform_reports alter column uploaded_by drop not null;
alter table public.platform_reports drop constraint if exists platform_reports_uploaded_by_fkey;
alter table public.platform_reports add constraint platform_reports_uploaded_by_fkey
  foreign key (uploaded_by) references public.profiles(id) on delete set null;

alter table public.employee_payments alter column entered_by drop not null;
alter table public.employee_payments drop constraint if exists employee_payments_entered_by_fkey;
alter table public.employee_payments add constraint employee_payments_entered_by_fkey
  foreign key (entered_by) references public.profiles(id) on delete set null;

alter table public.referral_entries alter column submitted_by drop not null;
alter table public.referral_entries drop constraint if exists referral_entries_submitted_by_fkey;
alter table public.referral_entries add constraint referral_entries_submitted_by_fkey
  foreign key (submitted_by) references public.profiles(id) on delete set null;

alter table public.pk_events alter column created_by drop not null;
alter table public.pk_events drop constraint if exists pk_events_created_by_fkey;
alter table public.pk_events add constraint pk_events_created_by_fkey
  foreign key (created_by) references public.profiles(id) on delete set null;

alter table public.room_assistant_followups alter column created_by drop not null;
alter table public.room_assistant_followups drop constraint if exists room_assistant_followups_created_by_fkey;
alter table public.room_assistant_followups add constraint room_assistant_followups_created_by_fkey
  foreign key (created_by) references public.profiles(id) on delete set null;

commit;
