begin;
create table if not exists public.reis_clientes(id uuid primary key default gen_random_uuid(), nome text not null check(length(trim(nome))>0), telefone text not null check(telefone ~ '^[0-9]{10,15}$'), cpf text check(cpf is null or cpf ~ '^[0-9]{11}$'), created_at timestamptz default now());
create table if not exists public.reis_vendas(id uuid primary key default gen_random_uuid(), cliente_id uuid references public.reis_clientes(id), produto_id text not null, produto text not null, formato integer not null check(formato in (0,10,30)), quantidade integer not null check(quantidade>0), total bigint not null check(total>0), metodo text not null check(metodo in ('pix','dinheiro','debito','cartao','crediario')), data_venda date not null, created_at timestamptz default now());
create table if not exists public.reis_parcelas(id uuid primary key default gen_random_uuid(), venda_id uuid not null references public.reis_vendas(id), numero integer not null, vencimento date not null, valor bigint not null check(valor>0), unique(venda_id,numero));
create table if not exists public.reis_pagamentos(id uuid primary key default gen_random_uuid(), parcela_id uuid not null references public.reis_parcelas(id), valor bigint not null check(valor>0), data_pagamento date not null default ((now() at time zone 'America/Sao_Paulo')::date), created_at timestamptz default now());
do $$ declare t text; begin foreach t in array array['reis_clientes','reis_vendas','reis_parcelas','reis_pagamentos'] loop
execute format('alter table public.%I enable row level security',t);
execute format('revoke all on public.%I from anon, authenticated, public',t);
execute format('grant select,insert,update on public.%I to authenticated',t);
execute format('drop policy if exists reis_admin_fin on public.%I',t);
execute format('create policy reis_admin_fin on public.%I for all to authenticated using ((select auth.uid()) = %L::uuid) with check ((select auth.uid()) = %L::uuid)',t,'3ca0c896-cef7-4ff6-964a-ffcf61b11cef','3ca0c896-cef7-4ff6-964a-ffcf61b11cef');
end loop; end $$;
create or replace function public.reis_registrar_venda(p_cliente uuid,p_produto text,p_formato integer,p_quantidade integer,p_total bigint,p_metodo text,p_data date,p_vencimentos date[]) returns uuid language plpgsql security invoker set search_path='' as $$
declare pr public.produtos%rowtype; v uuid; n integer; i integer; parcela uuid; cents bigint;
begin
if auth.uid() is distinct from '3ca0c896-cef7-4ff6-964a-ffcf61b11cef'::uuid then raise exception 'Acesso negado'; end if;
n:=coalesce(cardinality(p_vencimentos),0);
if p_quantidade is null or p_quantidade not between 1 and 100 or p_total is null or p_total<1 or p_total>100000000 or p_formato is null or p_formato not in (0,10,30) or p_data is null or p_metodo is null or p_metodo not in ('pix','dinheiro','debito','cartao','crediario') or n not between 1 and 36 or p_total<n then raise exception 'Dados inválidos'; end if;
if p_metodo not in ('crediario','cartao') and n<>1 then raise exception 'Venda à vista exige uma parcela';end if;
if p_metodo='crediario' and p_cliente is null then raise exception 'Selecione cliente';end if;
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
insert into public.reis_vendas(cliente_id,produto_id,produto,formato,quantidade,total,metodo,data_venda) values(p_cliente,p_produto,pr.name,p_formato,p_quantidade,p_total,p_metodo,p_data) returning id into v;
for i in 1..n loop
cents:=p_total/n+case when i<=p_total%n then 1 else 0 end;
insert into public.reis_parcelas(venda_id,numero,vencimento,valor) values(v,i,p_vencimentos[i],cents) returning id into parcela;
if p_metodo in ('pix','dinheiro','debito') then insert into public.reis_pagamentos(parcela_id,valor,data_pagamento) values(parcela,cents,p_data);end if;
end loop;
return v;end $$;
create or replace function public.reis_baixar_parcela(p_parcela uuid,p_valor bigint,p_data date) returns void language plpgsql security invoker set search_path='' as $$
declare v bigint; pago bigint;begin
if auth.uid() is distinct from '3ca0c896-cef7-4ff6-964a-ffcf61b11cef'::uuid then raise exception 'Acesso negado';end if;
select valor into v from public.reis_parcelas where id=p_parcela for update;
if not found then raise exception 'Parcela inexistente';end if;
select coalesce(sum(valor),0) into pago from public.reis_pagamentos where parcela_id=p_parcela;
if p_valor is null or p_valor<=0 or p_valor>v-pago or p_data is null then raise exception 'Valor inválido';end if;
insert into public.reis_pagamentos(parcela_id,valor,data_pagamento) values(p_parcela,p_valor,p_data);end $$;
revoke execute on function public.reis_registrar_venda(uuid,text,integer,integer,bigint,text,date,date[]) from public,anon;
revoke execute on function public.reis_baixar_parcela(uuid,bigint,date) from public,anon;
grant execute on function public.reis_registrar_venda(uuid,text,integer,integer,bigint,text,date,date[]) to authenticated;
grant execute on function public.reis_baixar_parcela(uuid,bigint,date) to authenticated;
notify pgrst,'reload schema';
commit;