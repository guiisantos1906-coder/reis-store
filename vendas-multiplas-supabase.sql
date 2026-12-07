begin;
alter table public.reis_vendas add column if not exists itens jsonb;
create or replace function public.reis_registrar_venda_itens(p_cliente uuid,p_itens jsonb,p_total bigint,p_metodo text,p_data date,p_vencimentos date[]) returns uuid language plpgsql security invoker set search_path='' as $$
declare pr public.produtos%rowtype; item record; v uuid; n integer; i integer; parcela uuid; cents bigint; nomes text[]:=array[]::text[]; detalhes jsonb:='[]'::jsonb; primeiro text; unidades integer:=0; formato integer:=0;
begin
if auth.uid() is distinct from '3ca0c896-cef7-4ff6-964a-ffcf61b11cef'::uuid then raise exception 'Acesso negado';end if;
n:=coalesce(cardinality(p_vencimentos),0);
if p_total is null or p_total<1 or p_total>100000000 or p_data is null or p_metodo is null or p_metodo not in ('pix','dinheiro','debito','cartao','crediario') or n not between 1 and 36 or p_total<n then raise exception 'Dados inválidos';end if;
if p_metodo not in ('crediario','cartao') and n<>1 then raise exception 'Venda à vista exige uma parcela';end if;
if p_metodo='crediario' and p_cliente is null then raise exception 'Selecione cliente';end if;
if exists(select 1 from unnest(p_vencimentos) d where d is null or d<p_data) then raise exception 'Vencimento inválido';end if;
if p_itens is null or jsonb_typeof(p_itens) is distinct from 'array' then raise exception 'Itens inválidos';end if;
if jsonb_array_length(p_itens) not between 1 and 100 then raise exception 'Itens inválidos';end if;
if exists(select 1 from jsonb_to_recordset(p_itens) as x(produto text,formato integer,quantidade integer) where produto is null or formato is null or formato not in (0,10,30) or quantidade is null or quantidade not between 1 and 100) then raise exception 'Item inválido';end if;
for item in select x.produto,x.formato,sum(x.quantidade)::integer quantidade from jsonb_to_recordset(p_itens) as x(produto text,formato integer,quantidade integer) group by x.produto,x.formato order by x.produto,x.formato loop
if item.quantidade>100 then raise exception 'Quantidade máxima por formato: 100';end if;
select * into pr from public.produtos where id::text=item.produto for update;
if not found then raise exception 'Produto inexistente';end if;
if item.formato=0 then
if not coalesce(pr.has_full,false) or coalesce(pr.stock_full,0)<item.quantidade then raise exception 'Estoque insuficiente: %',pr.name;end if;
update public.produtos set stock_full=stock_full-item.quantidade where id=pr.id;
else
if not coalesce(pr.has_decant,false) or coalesce(pr.decant_remaining_ml,0)-coalesce(pr.decant_loss_margin_ml,10)<item.formato*item.quantidade then raise exception 'Volume insuficiente: %',pr.name;end if;
update public.produtos set decant_remaining_ml=decant_remaining_ml-item.formato*item.quantidade where id=pr.id;
end if;
primeiro:=coalesce(primeiro,item.produto); formato:=case when unidades=0 then item.formato else 0 end; unidades:=unidades+item.quantidade;
nomes:=array_append(nomes,pr.name||' ('||item.quantidade||' × '||case when item.formato=0 then 'frasco' else item.formato||' ml' end||')');
detalhes:=detalhes||jsonb_build_array(jsonb_build_object('produto_id',item.produto,'nome',pr.name,'formato',item.formato,'quantidade',item.quantidade));
end loop;
insert into public.reis_vendas(cliente_id,produto_id,produto,formato,quantidade,total,metodo,data_venda,itens) values(p_cliente,primeiro,array_to_string(nomes,' + '),formato,unidades,p_total,p_metodo,p_data,detalhes) returning id into v;
for i in 1..n loop
cents:=p_total/n+case when i<=p_total%n then 1 else 0 end;
insert into public.reis_parcelas(venda_id,numero,vencimento,valor) values(v,i,p_vencimentos[i],cents) returning id into parcela;
if p_metodo in ('pix','dinheiro','debito') then insert into public.reis_pagamentos(parcela_id,valor,data_pagamento) values(parcela,cents,p_data);end if;
end loop;
return v;end $$;
revoke execute on function public.reis_registrar_venda_itens(uuid,jsonb,bigint,text,date,date[]) from public,anon;
grant execute on function public.reis_registrar_venda_itens(uuid,jsonb,bigint,text,date,date[]) to authenticated;
notify pgrst,'reload schema';
commit;