-- Run once in Supabase > SQL Editor (adds file sharing)
alter table public.messages
  add column if not exists file_path text,
  add column if not exists file_name text,
  add column if not exists file_mime text,
  add column if not exists file_size bigint;
alter table public.messages alter column body drop not null;
alter table public.messages drop constraint if exists messages_body_check;
alter table public.messages add constraint messages_body_check check (body is null or char_length(body) between 1 and 2000);
alter table public.messages drop constraint if exists messages_has_content;
alter table public.messages add constraint messages_has_content check (body is not null or file_path is not null);

insert into storage.buckets (id, name, public, file_size_limit)
values ('chat-files', 'chat-files', false, 26214400) on conflict (id) do nothing;
drop policy if exists "chat files upload" on storage.objects;
drop policy if exists "chat files read" on storage.objects;
create policy "chat files upload" on storage.objects for insert to authenticated
  with check (bucket_id = 'chat-files' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "chat files read" on storage.objects for select to authenticated
  using (bucket_id = 'chat-files');
