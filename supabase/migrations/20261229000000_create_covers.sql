-- Pooks' Books: online storage for people's own cover pictures
--
-- To use: paste this whole file into the Supabase SQL Editor and run it. It's
-- safe to run more than once. If anything fails, nothing is changed.

begin;

-- Private: nothing in it has a public address. The app shrinks pictures to
-- far below this size before sending them.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('covers', 'covers', false, 2097152, array['image/jpeg'])
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- Access: signed-in users can see, add and remove only the pictures in the
-- folder named after their own ID. Pictures are never changed, only replaced
-- by new ones, so there is no rule for updating.
drop policy if exists "Users can see their own covers" on storage.objects;
create policy "Users can see their own covers"
on storage.objects for select to authenticated
using (
  bucket_id = 'covers'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

drop policy if exists "Users can add their own covers" on storage.objects;
create policy "Users can add their own covers"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'covers'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

drop policy if exists "Users can remove their own covers" on storage.objects;
create policy "Users can remove their own covers"
on storage.objects for delete to authenticated
using (
  bucket_id = 'covers'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

commit;
