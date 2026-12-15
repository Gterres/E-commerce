-- =====================================================================
-- Tabelas de dados: vendas (notas do Bling), estoque Bling, estoque Microvix
-- =====================================================================

-- Uma linha por item de nota fiscal (já tratada pelas regras)
create table public.vendas_itens (
  numero            int     not null,
  serie             text    not null,
  codigo            text    not null,          -- SKU
  data_emissao      timestamp not null,
  situacao          text    not null,
  loja_bling        text    not null,          -- nome original no Bling
  canal             text    not null references public.canais (nome),
  cliente           text,
  uf                text,
  descricao         text,
  unidade           text,
  preco_custo       numeric(14,2) default 0,
  quantidade        numeric(14,3) not null default 0,
  valor_unitario    numeric(14,2) default 0,
  valor_total       numeric(14,2) not null default 0,
  base_ipi          numeric(14,2) default 0,
  ipi               numeric(14,2) not null default 0,
  frete             numeric(14,2) not null default 0,
  desconto          numeric(14,2) not null default 0,
  total             numeric(14,2) generated always as (valor_total + ipi + frete - desconto) stored,
  razao_social      text,
  cnpj              text,
  uf_unidade        text,
  iss               numeric(14,2) default 0,
  upload_id         bigint references public.uploads (id) on delete set null,
  primary key (numero, serie, codigo)
);
create index on public.vendas_itens (data_emissao);
create index on public.vendas_itens (canal, data_emissao);
create index on public.vendas_itens (codigo);
create index on public.vendas_itens (uf);

-- Foto diária do saldo de venda no Bling
create table public.estoque_bling (
  data_referencia     date not null,
  id                  bigint generated always as identity,
  codigo              text,                    -- pode vir vazio no Bling
  gtin                text,
  produto             text not null,
  unidade             text,
  quantidade          numeric(14,3) not null default 0,
  data_ultima_venda   date,
  upload_id           bigint references public.uploads (id) on delete cascade,
  primary key (data_referencia, id)
);
create index on public.estoque_bling (data_referencia, codigo);

-- Foto diária do saldo do Microvix (de onde sai a reposição)
create table public.estoque_microvix (
  data_referencia  date not null,
  codigo           text not null,
  nome             text,
  referencia       text,
  tipo_produto     text,
  empresa          text,
  saldo            numeric(14,3) not null default 0,
  upload_id        bigint references public.uploads (id) on delete cascade,
  primary key (data_referencia, codigo)
);
