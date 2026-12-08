-- Exclui exclusivamente uma venda e seus registros financeiros vinculados.
-- Repõe os produtos usando as quantidades gravadas na venda.
begin;
grant delete on public.reis_vendas, public.reis_parcelas, public.reis_pagamentos to authenticated;
create or replace function public.reis_excluir_venda_com_reposicao(p_venda uuid)
returns void
language plpgsql security invoker set search_path = ''
as $
declare
  venda public.reis_vendas%rowtype;
  itens_vendidos jsonb;
  item record;
begin
  if auth.uid() is distinct from '3ca0c896-cef7-4ff6-964a-ffcf61b11cef'::uuid then
    raise exception 'Acesso negado';
  end if;
  select * into venda from public.reis_vendas where id = p_venda for update;
  if not found then raise exception 'Venda não encontrada'; end if;
  itens_vendidos := coalesce(to_jsonb(venda)->'itens', 'null'::jsonb);
  if itens_vendidos = 'null'::jsonb then
    itens_vendidos := jsonb_build_array(jsonb_build_object(
      'produto_id', venda.produto_id, 'formato', venda.formato, 'quantidade', venda.quantidade));
  end if;
  if jsonb_typeof(itens_vendidos) <> 'array' or jsonb_array_length(itens_vendidos) = 0 then
    raise exception 'Itens da venda inválidos';
  end if;
  for item in select * from jsonb_to_recordset(itens_vendidos)
    as x(produto_id text, formato integer, quantidade integer) order by produto_id, formato
  loop
    if item.quantidade is null or item.quantidade <= 0 or item.formato is null or item.formato not in (0,10,30) then
      raise exception 'Formato ou quantidade inválida na venda';
    end if;
    if item.formato = 0 then
      update public.produtos set stock_full = stock_full + item.quantidade
        where id::text = item.produto_id and stock_full is not null;
    else
      update public.produtos set decant_remaining_ml = decant_remaining_ml + item.formato * item.quantidade
        where id::text = item.produto_id and decant_remaining_ml is not null;
    end if;
    if not found then raise exception 'Falha ao repor o estoque do produto %', item.produto_id; end if;
  end loop;
  perform 1 from public.reis_parcelas where venda_id = p_venda for update;
  delete from public.reis_pagamentos pg
    using public.reis_parcelas p
    where pg.parcela_id = p.id and p.venda_id = p_venda;
  delete from public.reis_parcelas where venda_id = p_venda;
  delete from public.reis_vendas where id = p_venda;
  if not found then raise exception 'Venda não excluída'; end if;
end;
$$;
revoke execute on function public.reis_excluir_venda_com_reposicao(uuid) from public, anon;
grant execute on function public.reis_excluir_venda_com_reposicao(uuid) to authenticated;
create or replace function public.reis_excluir_venda(p_venda uuid)
returns void language sql security invoker set search_path = ''
as $ select public.reis_excluir_venda_com_reposicao(p_venda); $;
revoke execute on function public.reis_excluir_venda(uuid) from public, anon;
grant execute on function public.reis_excluir_venda(uuid) to authenticated;
notify pgrst, 'reload schema';
commit;
