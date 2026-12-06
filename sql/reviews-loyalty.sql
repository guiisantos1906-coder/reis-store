-- REIS STORE: avaliações com moderação
-- Execute no SQL Editor do Supabase vinculado ao projeto cuyppgxhmssgmrzycnrc.

create table if not exists public.reis_reviews (
  id uuid primary key default gen_random_uuid(),
  product_id text not null,
  product_name text not null check (char_length(product_name) between 1 and 120),
  display_name text not null check (char_length(display_name) between 1 and 40),
  rating integer not null check (rating between 1 and 5),
  comment text not null check (char_length(comment) between 5 and 500),
  approved boolean not null default false,
  created_at timestamptz not null default now()
);

alter table public.reis_reviews enable row level security;

drop policy if exists "Public can read approved REIS reviews" on public.reis_reviews;
create policy "Public can read approved REIS reviews"
on public.reis_reviews for select to anon, authenticated
using (approved = true or (select auth.uid()) = '3ca0c896-cef7-4ff6-964a-ffcf61b11cef'::uuid);

drop policy if exists "Public can submit pending REIS reviews" on public.reis_reviews;
create policy "Public can submit pending REIS reviews"
on public.reis_reviews for insert to anon, authenticated
with check (
  approved = false
  and char_length(display_name) between 1 and 40
  and char_length(product_name) between 1 and 120
  and char_length(comment) between 5 and 500
  and rating between 1 and 5
);

drop policy if exists "REIS admin can moderate reviews" on public.reis_reviews;
create policy "REIS admin can moderate reviews"
on public.reis_reviews for update to authenticated
using ((select auth.uid()) = '3ca0c896-cef7-4ff6-964a-ffcf61b11cef'::uuid)
with check ((select auth.uid()) = '3ca0c896-cef7-4ff6-964a-ffcf61b11cef'::uuid);

drop policy if exists "REIS admin can delete reviews" on public.reis_reviews;
create policy "REIS admin can delete reviews"
on public.reis_reviews for delete to authenticated
using ((select auth.uid()) = '3ca0c896-cef7-4ff6-964a-ffcf61b11cef'::uuid);

grant select, insert on public.reis_reviews to anon;
grant select, insert, update, delete on public.reis_reviews to authenticated;
