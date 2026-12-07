begin;
alter table public.reis_parcelas add column if not exists arquivada boolean not null default false;
notify pgrst,'reload schema';
commit;