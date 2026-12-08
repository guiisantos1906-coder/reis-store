// @ts-nocheck
// Sandbox only. Prices are read from the store catalog with the customer's permissions.
const origin = "https://guiisantos1906-coder.github.io";
const headers = {"Access-Control-Max-Age":"600","Access-Control-Allow-Origin":origin,"Access-Control-Allow-Headers":"authorization, apikey, x-client-info, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const reply = (message, status=200) => Response.json(message,{status,headers});
Deno.serve(async req => {
  if(req.method==="OPTIONS") return new Response(null,{headers});
  if(req.method!=="POST") return reply({error:"Método inválido."},405);
  try {
    const token=Deno.env.get("PAGBANK_SANDBOX_TOKEN")?.trim().replace(/^Bearer\s+/i, "");
    if(!token) return reply({error:"Teste PagBank ainda não configurado."},503);
    const base=Deno.env.get("SUPABASE_URL");
    const dbHeaders={apikey:Deno.env.get("SUPABASE_ANON_KEY"),Authorization:req.headers.get("Authorization")||""};
    const {cart}=await req.json();
    if(!Array.isArray(cart)||!cart.length||cart.length>50) return reply({error:"Carrinho inválido."},400);
    const lines = [];
    for (const item of cart) {
      const match = typeof item?.id === "string" && /^(\d{1,19})(?:-decant(10|30))?$/.exec(item.id);
      if (!match || !Number.isInteger(item.qty) || item.qty < 1 || item.qty > 99)
        return reply({error:"Item inválido."},400);
      lines.push({item, id:match[1], ml:Number(match[2] || 0)});
    }
    const ids = [...new Set(lines.map(line => line.id))];
    const url = new URL("/rest/v1/produtos",base);
    url.searchParams.set("id", "in.(" + ids.join(",") + ")");
    url.searchParams.set("active", "eq.true");
    url.searchParams.set("select","id,name,price_full,price_d10,price_d30,has_full,has_decant,stock_full,decant_remaining_ml,decant_loss_margin_ml");
    const [user, catalog] = await Promise.all([
      fetch(base+"/auth/v1/user",{headers:dbHeaders}),
      fetch(url,{headers:dbHeaders})
    ]);
    if (!user.ok) return reply({error:"Entre na sua conta para testar."},401);
    if (!catalog.ok) throw Error();
    const products = new Map((await catalog.json()).map(p => [String(p.id), p]));
    const items=[];
    for (const {item, id, ml} of lines) {
      const p = products.get(id);
      if(!p||(ml?(p.has_decant===false||Number(p.decant_remaining_ml)-(p.decant_loss_margin_ml??10)<ml*item.qty):(p.has_full===false||p.stock_full<item.qty)))return reply({error:"Produto indisponível no catálogo de teste."},400);
      const price=Math.round(Number(ml?p["price_d"+ml]:p.price_full)*100);
      if(!Number.isSafeInteger(price)||price<1)return reply({error:"Preço indisponível."},400);
      items.push({reference_id:item.id,name:p.name+(ml?" · "+ml+" ml":""),quantity:item.qty,unit_amount:price});
    }
    const response=await fetch("https://sandbox.api.pagseguro.com/checkouts",{method:"POST",headers:{Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify({reference_id:crypto.randomUUID(),items,payment_methods:[{type:"PIX"},{type:"CREDIT_CARD"}],payment_methods_configs:[{type:"CREDIT_CARD",config_options:[{option:"INSTALLMENTS_LIMIT",value:"3"}]}],redirect_url:origin+"/reis-store/teste-3.0.html?pagbank=teste"})});
    if (!response.ok) {
      const body = await response.json().catch(() => null);
      const issue = body?.error_messages?.[0];
      const code = String(issue?.code ?? "");
      const field = String(issue?.parameter_name ?? "");
      const details = [response.status];
      if (/^[a-z0-9_-]{1,60}$/i.test(code)) details.push(code);
      if (/^[a-z_][a-z0-9_.\[\]-]{0,99}$/i.test(field)) details.push(field);
      console.warn("pagbank-sandbox", ...details);
      const message = response.status === 401 ? "O PagBank não aceitou a credencial de sandbox." :
        response.status === 403 ? "O PagBank não autorizou esse checkout para a conta de teste." :
        "O PagBank não criou o checkout de teste.";
      return reply({error: message + " (" + details.join(" · ") + ")"}, 502);
    }
    const result=await response.json();
    const link=new URL(result.links.find(x=>x.rel==="PAY").href);
    if(link.protocol!=="https:"||!/(^|\.)(pagseguro\.uol\.com\.br|pagseguro\.com|pagbank\.com\.br)$/.test(link.hostname))throw Error();
    return reply({url:link.href});
  }catch{return reply({error:"Falha ao preparar o pagamento de teste."},502);}
});