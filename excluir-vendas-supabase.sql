-- Exclui exclusivamente uma venda e seus registros financeiros vinculados.
-- Não altera cadastro do cliente, outras vendas ou estoque.
begin;
grant delete on public.reis_vendas, public.reis_parcelas, public.reis_pagamentos to authenticated;
create or replace function public.reis_excluir_venda(p_venda uuid)
returns void
language plpgsql security invoker set search_path = ''
as $$
begin
  if auth.uid() is distinct from '3ca0c896-cef7-4ff6-964a-ffcf61b11cef'::uuid then
    raise exception 'Acesso negado';
  end if;
  perform 1 from public.reis_vendas where id = p_venda for update;
  if not found then raise exception 'Venda não encontrada'; end if;
  perform 1 from public.reis_parcelas where venda_id = p_venda for update;
  delete from public.reis_pagamentos pg
    using public.reis_parcelas p
    where pg.parcela_id = p.id and p.venda_id = p_venda;
  delete from public.reis_parcelas where venda_id = p_venda;
  delete from public.reis_vendas where id = p_venda;
  if not found then raise exception 'Venda não excluída'; end if;
end;
$$;
revoke execute on function public.reis_excluir_venda(uuid) from public, anon;
grant execute on function public.reis_excluir_venda(uuid) to authenticated;
notify pgrst, 'reload schema';
commit;
