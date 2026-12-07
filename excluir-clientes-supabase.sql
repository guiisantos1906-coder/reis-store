begin;
alter table public.reis_clientes add column if not exists arquivado boolean not null default false;
alter table public.reis_clientes add column if not exists auth_user_id uuid references auth.users(id) on delete set null;
grant delete on public.reis_clientes to authenticated;
drop policy if exists reis_admin_cliente_delete on public.reis_clientes;
create policy reis_admin_cliente_delete on public.reis_clientes for delete to authenticated using ((select auth.uid())='3ca0c896-cef7-4ff6-964a-ffcf61b11cef'::uuid and auth_user_id is null);
create or replace function public.reis_excluir_cliente(p_cliente uuid) returns text
language plpgsql security invoker set search_path='' as $$
declare c public.reis_clientes%rowtype;
begin
if auth.uid() is distinct from '3ca0c896-cef7-4ff6-964a-ffcf61b11cef'::uuid then raise exception 'Acesso negado'; end if;
select * into c from public.reis_clientes where id=p_cliente for update;
if not found then raise exception 'Cliente não encontrado';end if;
if c.auth_user_id is not null or exists(select 1 from public.reis_vendas where cliente_id=p_cliente) then
update public.reis_clientes set arquivado=true where id=p_cliente;
return 'arquivado';
end if;
delete from public.reis_clientes where id=p_cliente;
if not found then raise exception 'Não foi possível excluir';end if;
return 'excluido';
end $$;
revoke execute on function public.reis_excluir_cliente(uuid) from public,anon;
grant execute on function public.reis_excluir_cliente(uuid) to authenticated;
notify pgrst,'reload schema';
commit;