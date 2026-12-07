begin;
lock table public.produtos in share row exclusive mode;

with lote(nome, marca, foto, aliases) as (values
 ('Maktub La Vie','Bidaya','maktub-la-vie',array['maktublavie']),
 ('S*X On The Rocks','Bidaya','sx-on-the-rocks',array['sxontherocks','sexontherocks']),
 ('Fakhar Platin','Lattafa','fakhar-platin',array['fakharplatin','fakharplatinum']),
 ('Dynasty','Lattafa','dynasty',array['dynasty']),
 ('Ocean Rush','Rayhaan','ocean-rush',array['oceanrush','oceanrushforhim']),
 ('Al Noble Ameer','Lattafa','al-noble-ameer',array['alnobleameer']),
 ('No.2 Men','Maison Alhambra','no-2-men',array['no2men']),
 ('Maahir','Lattafa','maahir',array['maahir','maahirgold']),
 ('The Kingdom Man','Lattafa','the-kingdom-man',array['thekingdom','thekingdomman','thekingdommen','thekingdomformen']),
 ('Ameer Al Arab','Asdaaf','ameer-al-arab',array['ameeralarab']),
 ('Spectre Ghost','French Avenue','spectre-ghost',array['spectreghost','ghostspectre'])
)
insert into public.produtos
 (name,brand,img_full,active,has_full,has_decant,price_full,price_d10,price_d30,
  stock_full,stock_d10,stock_d30,decant_initial_ml,decant_remaining_ml,decant_loss_margin_ml)
select nome,marca,'assets/perfumes/' || foto || '.webp',false,true,false,0,0,0,0,0,0,0,0,0
from lote
where not exists (
 select 1 from public.produtos p
 where regexp_replace(
  replace(regexp_replace(lower(p.name),'[^a-z0-9]','','g'),regexp_replace(lower(marca),'[^a-z0-9]','','g'),''),
  '(100|80)ml$','') = any(aliases)
)
returning name as perfume, active as ativo, price_full as preco, stock_full as estoque;
commit;
