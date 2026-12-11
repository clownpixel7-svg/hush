-- Run once in Supabase > SQL Editor
create table public.profiles (
  id uuid primary key references auth.users on delete cascade,
  username text unique not null check (username ~ '^[a-z0-9_.]{3,20}$'),
  created_at timestamptz default now());
alter table public.profiles enable row level security;
create policy "profiles readable" on public.profiles for select to anon, authenticated using (true);

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, username) values (new.id, lower(new.raw_user_meta_data->>'username'));
  return new;
end; $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute procedure public.handle_new_user();

create table public.friendships (
  id bigint generated always as identity primary key,
  requester uuid not null references public.profiles(id) on delete cascade,
  addressee uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','accepted')),
  created_at timestamptz default now(),
  unique (requester, addressee), check (requester <> addressee));
alter table public.friendships enable row level security;
create policy "see own" on public.friendships for select to authenticated using (auth.uid() in (requester, addressee));
create policy "send request" on public.friendships for insert to authenticated with check (auth.uid() = requester and status = 'pending');
create policy "accept" on public.friendships for update to authenticated using (auth.uid() = addressee) with check (status = 'accepted');
create policy "remove" on public.friendships for delete to authenticated using (auth.uid() in (requester, addressee));

create table public.messages (
  id bigint generated always as identity primary key,
  sender uuid not null references public.profiles(id) on delete cascade,
  receiver uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz default now());
create index on public.messages (created_at desc);
alter table public.messages enable row level security;
create policy "read own" on public.messages for select to authenticated using (auth.uid() in (sender, receiver));
create policy "send to friends" on public.messages for insert to authenticated with check (
  auth.uid() = messages.sender and exists (select 1 from public.friendships f where f.status = 'accepted' and
  ((f.requester = messages.sender and f.addressee = messages.receiver) or (f.requester = messages.receiver and f.addressee = messages.sender))));

alter publication supabase_realtime add table public.friendships, public.messages;
