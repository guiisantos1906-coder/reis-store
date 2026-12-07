begin;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('reis-fotos', 'reis-fotos', true, 6291456,
        array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

drop policy if exists "Admin envia fotos da Reis Store" on storage.objects;
create policy "Admin envia fotos da Reis Store" on storage.objects
for insert to authenticated
with check (
  bucket_id = 'reis-fotos'
  and (select auth.uid()) = '3ca0c896-cef7-4ff6-964a-ffcf61b11cef'::uuid
);

commit;
