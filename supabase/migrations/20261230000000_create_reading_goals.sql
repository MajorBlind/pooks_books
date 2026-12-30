-- Pooks' Books: yearly reading goals for sync
--
-- To use: paste this whole file into the Supabase SQL Editor and run it. It's
-- safe to run more than once. If anything fails, nothing is changed.
-- Needs 20261228000000_create_books.sql to have been run first.

begin;

-- One row per year per user
create table if not exists public.reading_goals (
  user_id uuid not null default auth.uid()
    references auth.users (id) on delete cascade,
  year smallint not null check (year between 2000 and 2200),
  -- null means the goal was removed, so that other devices find out
  goal smallint check (goal between 1 and 1000),

  -- Set by the device, in milliseconds since 1970 (UTC)
  updated_at bigint not null check (updated_at > 0),
  -- Set by the server
  changed_at timestamptz not null default clock_timestamp(),

  primary key (user_id, year)
);

-- The same rule as for books: the newest edit wins. The function only uses
-- updated_at and changed_at, which both tables have.
drop trigger if exists reading_goals_before_write on public.reading_goals;
create trigger reading_goals_before_write
before insert or update on public.reading_goals
for each row execute function public.books_before_write();

-- Access: signed-in users can read, add and edit only their own goals.
-- Signed-out visitors get nothing.
alter table public.reading_goals enable row level security;

revoke all on table public.reading_goals from public, anon, authenticated;
grant select, insert, update on table public.reading_goals to authenticated;

drop policy if exists "Users can read their own goals" on public.reading_goals;
create policy "Users can read their own goals"
on public.reading_goals for select to authenticated
using ((select auth.uid()) = user_id);

drop policy if exists "Users can add their own goals" on public.reading_goals;
create policy "Users can add their own goals"
on public.reading_goals for insert to authenticated
with check ((select auth.uid()) = user_id);

drop policy if exists "Users can edit their own goals" on public.reading_goals;
create policy "Users can edit their own goals"
on public.reading_goals for update to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

commit;
