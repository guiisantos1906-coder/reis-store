ALTER TABLE public.produtos
  ADD COLUMN IF NOT EXISTS fragrance_description TEXT,
  ADD COLUMN IF NOT EXISTS fragrance_image_url TEXT;

COMMENT ON COLUMN public.produtos.fragrance_description IS 'Descrição editável exibida na seção Sobre a fragrância da loja';
COMMENT ON COLUMN public.produtos.fragrance_image_url IS 'URL pública da imagem exibida na seção Sobre a fragrância da loja';
