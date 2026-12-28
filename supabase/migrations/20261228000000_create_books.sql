-- Pooks' Books: online library for sync
--
-- To use: paste this whole file into the Supabase SQL Editor and run it once.
-- It runs as one transaction, so if anything fails, nothing is changed.

begin;

-- One row per book per user, matching the app's own books table.
create table public.books (
  user_id uuid not null default auth.uid()
    references auth.users (id) on delete cascade,
  -- The shared ID the app gives each book
  uuid uuid not null,

  title text not null check (length(title) <= 2000),
  author text not null check (length(author) <= 2000),
  series text check (length(series) <= 2000),
  status text not null check (status in ('wantToRead', 'reading', 'read')),
  start_date date,
  finish_date date,
  rating double precision check (rating between 0 and 5),
  spice_rating smallint check (spice_rating between 0 and 5),
  notes text check (length(notes) <= 200000),
  summary text check (length(summary) <= 200000),
  quote text check (length(quote) <= 200000),
  cover_path text check (length(cover_path) <= 2000),
  characters jsonb not null default '[]'
    check (jsonb_typeof(characters) = 'array' and length(characters::text) <= 200000),
  feelings jsonb not null default '[]'
    check (jsonb_typeof(feelings) = 'array' and length(feelings::text) <= 200000),
  -- null means "Maybe"
  would_recommend boolean,

  -- Set by the device, in milliseconds since 1970 (UTC)
  updated_at bigint not null check (updated_at > 0),
  deleted_at bigint check (deleted_at > 0),
  -- Set by the server, so devices can ask only for what changed recently
  changed_at timestamptz not null default clock_timestamp(),

  -- Including user_id means one user's IDs can never clash with another's
  primary key (user_id, uuid)
);

create index books_user_changed on public.books (user_id, changed_at);

-- Newest edit wins, enforced here so an out-of-date device can't overwrite
-- a newer edit.
create function public.books_before_write()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  -- A device with its clock far ahead would otherwise win every conflict
  if new.updated_at > extract(epoch from clock_timestamp()) * 1000 + 86400000 then
    raise exception 'device_clock_ahead'
      using hint = 'Check the date and time on this device.';
  end if;

  if tg_op = 'UPDATE' and new.updated_at <= old.updated_at then
    return null; -- Skip this row and keep the version already stored
  end if;

  new.changed_at := clock_timestamp();
  return new;
end;
$$;

create trigger books_before_write
before insert or update on public.books
for each row execute function public.books_before_write();

-- Access: signed-in users can read, add and edit only their own books.
-- Signed-out visitors get nothing. Nobody can remove rows directly, because
-- the app marks books as deleted so that other devices find out.
alter table public.books enable row level security;

revoke all on table public.books from public, anon, authenticated;
grant select, insert, update on table public.books to authenticated;

create policy "Users can read their own books"
on public.books for select to authenticated
using ((select auth.uid()) = user_id);

create policy "Users can add their own books"
on public.books for insert to authenticated
with check ((select auth.uid()) = user_id);

create policy "Users can edit their own books"
on public.books for update to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

-- Lets a signed-in user delete their own account. Their online books go with
-- it. It takes no input, so it can't be pointed at anyone else's account.
create function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'not_signed_in';
  end if;
  delete from auth.users where id = auth.uid();
end;
$$;

revoke execute on function public.books_before_write() from public, anon, authenticated;
revoke execute on function public.delete_my_account() from public, anon, authenticated;
grant execute on function public.delete_my_account() to authenticated;

commit;
