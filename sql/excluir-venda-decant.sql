begin;

create or replace function public.excluir_venda_decant(p_movimento_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  venda public.decant_movements%rowtype;
begin
  if auth.uid() is distinct from '3ca0c896-cef7-4ff6-964a-ffcf61b11cef'::uuid then
    raise exception 'Acesso não autorizado.';
  end if;

  delete from public.decant_movements
    where id = p_movimento_id
    returning * into venda;
  if not found then
    raise exception 'Esta venda já foi excluída ou não existe.';
  end if;

  update public.produtos
  set decant_remaining_ml = decant_remaining_ml + venda.volume_ml * venda.quantity
  where id::text = venda.product_id
    and decant_remaining_ml + venda.volume_ml * venda.quantity <= decant_initial_ml;
  if not found then
    raise exception 'Confira o cadastro do perfume e a capacidade do frasco antes de excluir.';
  end if;
end;
$$;

revoke all on function public.excluir_venda_decant(bigint) from public, anon;
grant execute on function public.excluir_venda_decant(bigint) to authenticated;
notify pgrst, 'reload schema';
commit;
