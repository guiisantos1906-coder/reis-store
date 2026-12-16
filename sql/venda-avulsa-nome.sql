-- REIS STORE | Nome do cliente na venda avulsa
-- Execute este arquivo inteiro no SQL Editor do projeto Supabase (uma vez),
-- DEPOIS de sql/venda-avulsa-observacao.sql. Pode ser executado de novo sem problema.
--
-- O que muda:
-- 1. reis_vendas ganha a coluna opcional "cliente_avulso_nome" (até 80 caracteres).
--    Vendas antigas ficam com null; nada é apagado.
-- 2. As RPCs reis_registrar_venda e reis_registrar_venda_itens passam a aceitar
--    p_cliente_nome (opcional, padrão null). Chamadas antigas continuam funcionando.
--    O nome só é gravado quando a venda é sem cliente cadastrado (p_cliente nulo).
-- Baixa de estoque, parcelas, pagamentos, regra "avulso só à vista" e permissões continuam iguais.

begin;

alter table public.reis_vendas add column if not exists cliente_avulso_nome text;

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'reis_vendas_cliente_avulso_nome_tamanho') then
    alter table public.reis_vendas
      add constraint reis_vendas_cliente_avulso_nome_tamanho check (cliente_avulso_nome is null or length(cliente_avulso_nome) <= 80);
  end if;
end $$;

-- Remove TODAS as assinaturas anteriores (original, com observação e esta mesma),
-- para o PostgREST nunca ver duas versões da mesma função.
drop function if exists public.reis_registrar_venda(uuid,text,integer,integer,bigint,text,date,date[]);
drop function if exists public.reis_registrar_venda(uuid,text,integer,integer,bigint,text,date,date[],text);
drop function if exists public.reis_registrar_venda(uuid,text,integer,integer,bigint,text,date,date[],text,text);
drop function if exists public.reis_registrar_venda_itens(uuid,jsonb,bigint,text,date,date[]);
drop function if exists public.reis_registrar_venda_itens(uuid,jsonb,bigint,text,date,date[],text);
drop function if exists public.reis_registrar_venda_itens(uuid,jsonb,bigint,text,date,date[],text,text);

create or replace function public.reis_registrar_venda(p_cliente uuid,p_produto text,p_formato integer,p_quantidade integer,p_total bigint,p_metodo text,p_data date,p_vencimentos date[],p_observacao text default null,p_cliente_nome text default null) returns uuid language plpgsql security invoker set search_path='' as $$
declare pr public.produtos%rowtype; v uuid; n integer; i integer; parcela uuid; cents bigint; obs text; nome_avulso text;
begin
if auth.uid() is distinct from '3ca0c896-cef7-4ff6-964a-ffcf61b11cef'::uuid then raise exception 'Acesso negado'; end if;
n:=coalesce(cardinality(p_vencimentos),0);
obs:=nullif(btrim(coalesce(p_observacao,'')),'');
nome_avulso:=case when p_cliente is null then nullif(btrim(coalesce(p_cliente_nome,'')),'') end;
if p_quantidade is null or p_quantidade not between 1 and 100 or p_total is null or p_total<1 or p_total>100000000 or p_formato is null or p_formato not in (0,10,30) or p_data is null or p_metodo is null or p_metodo not in ('pix','dinheiro','debito','cartao','crediario') or n not between 1 and 36 or p_total<n then raise exception 'Dados inválidos'; end if;
if obs is not null and length(obs)>140 then raise exception 'Observação muito longa (máximo 140 caracteres)';end if;
if nome_avulso is not null and length(nome_avulso)>80 then raise exception 'Nome do cliente avulso muito longo (máximo 80 caracteres)';end if;
if p_metodo not in ('crediario','cartao') and n<>1 then raise exception 'Venda à vista exige uma parcela';end if;
if p_metodo='crediario' and p_cliente is null then raise exception 'Selecione cliente';end if;
if p_cliente is null and p_metodo not in ('pix','dinheiro','debito') then raise exception 'Venda avulsa (sem cadastro) é somente à vista: PIX, dinheiro ou débito';end if;
if exists(select 1 from unnest(p_vencimentos) d where d is null or d<p_data) then raise exception 'Vencimento inválido';end if;
select * into pr from public.produtos where id::text=p_produto for update;
if not found then raise exception 'Produto inexistente'; end if;
if p_formato=0 then
if coalesce(pr.has_full,false)=false or coalesce(pr.stock_full,0)<p_quantidade then raise exception 'Estoque insuficiente';end if;
update public.produtos set stock_full=stock_full-p_quantidade where id=pr.id;
else
if coalesce(pr.has_decant,false)=false or coalesce(pr.decant_remaining_ml,0)-coalesce(pr.decant_loss_margin_ml,10)<p_formato*p_quantidade then raise exception 'Volume insuficiente';end if;
update public.produtos set decant_remaining_ml=decant_remaining_ml-p_formato*p_quantidade where id=pr.id;
end if;
insert into public.reis_vendas(cliente_id,produto_id,produto,formato,quantidade,total,metodo,data_venda,observacao,cliente_avulso_nome) values(p_cliente,p_produto,pr.name,p_formato,p_quantidade,p_total,p_metodo,p_data,obs,nome_avulso) returning id into v;
for i in 1..n loop
cents:=p_total/n+case when i<=p_total%n then 1 else 0 end;
insert into public.reis_parcelas(venda_id,numero,vencimento,valor) values(v,i,p_vencimentos[i],cents) returning id into parcela;
if p_metodo in ('pix','dinheiro','debito') then insert into public.reis_pagamentos(parcela_id,valor,data_pagamento) values(parcela,cents,p_data);end if;
end loop;
return v;end $$;

create or replace function public.reis_registrar_venda_itens(p_cliente uuid,p_itens jsonb,p_total bigint,p_metodo text,p_data date,p_vencimentos date[],p_observacao text default null,p_cliente_nome text default null) returns uuid language plpgsql security invoker set search_path='' as $$
declare pr public.produtos%rowtype; item record; v uuid; n integer; i integer; parcela uuid; cents bigint; nomes text[]:=array[]::text[]; detalhes jsonb:='[]'::jsonb; primeiro text; unidades integer:=0; v_formato integer:=0; obs text; nome_avulso text;
begin
if auth.uid() is distinct from '3ca0c896-cef7-4ff6-964a-ffcf61b11cef'::uuid then raise exception 'Acesso negado';end if;
n:=coalesce(cardinality(p_vencimentos),0);
obs:=nullif(btrim(coalesce(p_observacao,'')),'');
nome_avulso:=case when p_cliente is null then nullif(btrim(coalesce(p_cliente_nome,'')),'') end;
if p_total is null or p_total<1 or p_total>100000000 or p_data is null or p_metodo is null or p_metodo not in ('pix','dinheiro','debito','cartao','crediario') or n not between 1 and 36 or p_total<n then raise exception 'Dados inválidos';end if;
if obs is not null and length(obs)>140 then raise exception 'Observação muito longa (máximo 140 caracteres)';end if;
if nome_avulso is not null and length(nome_avulso)>80 then raise exception 'Nome do cliente avulso muito longo (máximo 80 caracteres)';end if;
if p_metodo not in ('crediario','cartao') and n<>1 then raise exception 'Venda à vista exige uma parcela';end if;
if p_metodo='crediario' and p_cliente is null then raise exception 'Selecione cliente';end if;
if p_cliente is null and p_metodo not in ('pix','dinheiro','debito') then raise exception 'Venda avulsa (sem cadastro) é somente à vista: PIX, dinheiro ou débito';end if;
if exists(select 1 from unnest(p_vencimentos) d where d is null or d<p_data) then raise exception 'Vencimento inválido';end if;
if p_itens is null or jsonb_typeof(p_itens) is distinct from 'array' then raise exception 'Itens inválidos';end if;
if jsonb_array_length(p_itens) not between 1 and 100 then raise exception 'Itens inválidos';end if;
if exists(select 1 from jsonb_to_recordset(p_itens) as x(produto text,formato integer,quantidade integer) where x.produto is null or x.formato is null or x.formato not in (0,10,30) or x.quantidade is null or x.quantidade not between 1 and 100) then raise exception 'Item inválido';end if;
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
primeiro:=coalesce(primeiro,item.produto); v_formato:=case when unidades=0 then item.formato else 0 end; unidades:=unidades+item.quantidade;
nomes:=array_append(nomes,pr.name||' ('||item.quantidade||' × '||case when item.formato=0 then 'frasco' else item.formato||' ml' end||')');
detalhes:=detalhes||jsonb_build_array(jsonb_build_object('produto_id',item.produto,'nome',pr.name,'formato',item.formato,'quantidade',item.quantidade));
end loop;
insert into public.reis_vendas(cliente_id,produto_id,produto,formato,quantidade,total,metodo,data_venda,itens,observacao,cliente_avulso_nome) values(p_cliente,primeiro,array_to_string(nomes,' + '),v_formato,unidades,p_total,p_metodo,p_data,detalhes,obs,nome_avulso) returning id into v;
for i in 1..n loop
cents:=p_total/n+case when i<=p_total%n then 1 else 0 end;
insert into public.reis_parcelas(venda_id,numero,vencimento,valor) values(v,i,p_vencimentos[i],cents) returning id into parcela;
if p_metodo in ('pix','dinheiro','debito') then insert into public.reis_pagamentos(parcela_id,valor,data_pagamento) values(parcela,cents,p_data);end if;
end loop;
return v;end $$;

revoke execute on function public.reis_registrar_venda(uuid,text,integer,integer,bigint,text,date,date[],text,text) from public,anon;
revoke execute on function public.reis_registrar_venda_itens(uuid,jsonb,bigint,text,date,date[],text,text) from public,anon;
grant execute on function public.reis_registrar_venda(uuid,text,integer,integer,bigint,text,date,date[],text,text) to authenticated;
grant execute on function public.reis_registrar_venda_itens(uuid,jsonb,bigint,text,date,date[],text,text) to authenticated;
notify pgrst,'reload schema';
commit;
