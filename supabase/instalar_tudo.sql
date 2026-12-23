-- Arquivo único para colar no SQL Editor do Supabase (gerado a partir de supabase/migrations)

-- >>> supabase/migrations/20261214000001_base.sql
-- =====================================================================
-- Sistema de Controle de E-commerce Customic — estrutura base
-- Contas e níveis de acesso, uploads, canais e regras de negócio
-- =====================================================================

-- ---------- Níveis de acesso ----------
create type public.papel_usuario as enum ('admin', 'editor', 'visualizador');

create table public.perfis (
  id         uuid primary key references auth.users (id) on delete cascade,
  nome       text,
  email      text,
  papel      public.papel_usuario not null default 'visualizador',
  ativo      boolean not null default true,
  criado_em  timestamptz not null default now()
);
comment on table public.perfis is 'Um perfil por usuário. admin: tudo; editor: sobe planilhas e altera dados; visualizador: só consulta.';

-- Papel do usuário logado (security definer evita recursão nas policies)
create or replace function public.meu_papel()
returns public.papel_usuario
language sql stable security definer set search_path = public as $$
  select papel from public.perfis where id = auth.uid() and ativo
$$;

create or replace function public.pode_editar()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.meu_papel() in ('admin', 'editor'), false)
$$;

create or replace function public.eh_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.meu_papel() = 'admin', false)
$$;

-- Cria o perfil automaticamente quando alguém é convidado/cadastrado.
-- O primeiro usuário do sistema vira admin; os demais entram como visualizador.
create or replace function public.criar_perfil_novo_usuario()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.perfis (id, email, nome, papel)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data ->> 'nome', split_part(new.email, '@', 1)),
    (case when exists (select 1 from public.perfis) then 'visualizador' else 'admin' end)::public.papel_usuario
  );
  return new;
end $$;

create trigger ao_criar_usuario
  after insert on auth.users
  for each row execute function public.criar_perfil_novo_usuario();

-- ---------- Canais de venda ----------
create table public.canais (
  nome   text primary key,
  ativo  boolean not null default true,
  ordem  int not null default 100
);

-- Como o nome da loja vem do Bling -> canal no sistema (regras confirmadas em 14/12/2026)
create table public.mapa_lojas_bling (
  loja_bling        text not null,
  razao_social_like text not null default '%',   -- filtro opcional por empresa emissora
  canal             text not null references public.canais (nome),
  prioridade        int  not null default 100,   -- menor = avaliado primeiro
  primary key (loja_bling, razao_social_like)
);

insert into public.canais (nome, ordem) values
  ('MERCADO LIVRE - Customic', 10),
  ('FULL', 20),
  ('SITE CUSTOMIC', 30),
  ('Mercado Livre - Pikki', 40),
  ('Mercado Livre - Popsockets', 45),
  ('AMAZON', 50),
  ('Amazon FBA Classic (Fulfillment)', 60),
  ('MAGALU', 70),
  ('TikTok Customic', 80);

insert into public.mapa_lojas_bling (loja_bling, razao_social_like, canal, prioridade) values
  ('MERCADO LIVRE - Customic', '%EIRELI%', 'FULL', 10),
  ('MERCADO LIVRE - Customic', '%', 'MERCADO LIVRE - Customic', 100),
  ('Convertr', '%', 'SITE CUSTOMIC', 100),
  ('SITE CUSTOMIC', '%', 'SITE CUSTOMIC', 100),
  ('FULL', '%', 'FULL', 100),
  ('Amazon FBA Classic (Fulfillment) *USAR ESSA*', '%', 'Amazon FBA Classic (Fulfillment)', 100),
  ('Amazon FBA Classic (Fulfillment)', '%', 'Amazon FBA Classic (Fulfillment)', 100),
  ('AMAZON2', '%', 'AMAZON', 100),
  ('AMAZON', '%', 'AMAZON', 100),
  ('MAGALU3', '%', 'MAGALU', 100),
  ('MAGALU', '%', 'MAGALU', 100),
  ('Mercado Livre - Pikki', '%', 'Mercado Livre - Pikki', 100),
  ('Mercado Livre - Popsockets', '%', 'Mercado Livre - Popsockets', 100),
  ('TikTok Customic', '%', 'TikTok Customic', 100);

-- ---------- Parâmetros de negócio ----------
create table public.parametros (
  chave      text primary key,
  valor      numeric not null,
  descricao  text
);
insert into public.parametros values
  ('estoque_maximo_sku', 3, 'Saldo máximo por SKU no estoque de venda (Bling)'),
  ('meses_venda_reposicao', 6, 'Só repõe SKU com venda nos últimos N meses');

-- ---------- Registro de uploads ----------
create type public.tipo_upload as enum ('vendas_bling', 'estoque_bling', 'estoque_microvix');

create table public.uploads (
  id                bigint generated always as identity primary key,
  tipo              public.tipo_upload not null,
  arquivo           text,
  enviado_por       uuid references public.perfis (id) default auth.uid(),
  enviado_em        timestamptz not null default now(),
  data_referencia   date not null default current_date,
  linhas_lidas      int,
  linhas_importadas int,
  linhas_removidas  jsonb,     -- ex.: {"Cancelada": 68, "Cliente AMAZON/PULZ": 138}
  observacao        text
);

-- >>> supabase/migrations/20261214000002_dados.sql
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

-- >>> supabase/migrations/20261214000003_importacao.sql
-- =====================================================================
-- Funções de importação. O site lê a planilha e envia as linhas em JSON
-- (chaves = nomes das colunas originais). As regras ficam aqui no banco.
-- =====================================================================

-- Converte "1.234,56" / "1234,56" / "1234.56" em numeric
create or replace function public.num_br(t text)
returns numeric language sql immutable as $$
  select case
    when t is null or btrim(t) in ('', '-') then 0
    when t ~ ',' then replace(replace(btrim(t), '.', ''), ',', '.')::numeric
    else btrim(t)::numeric
  end
$$;

create or replace function public.canal_da_loja(p_loja text, p_razao text)
returns text language sql stable as $$
  select m.canal from public.mapa_lojas_bling m
  where m.loja_bling = btrim(p_loja) and coalesce(p_razao, '') ilike m.razao_social_like
  order by m.prioridade limit 1
$$;

-- ---------- Vendas (relatório de notas do Bling) ----------
-- Regras: remove Cancelada, loja "-" e cliente com AMAZON/PULZ; mapeia loja -> canal;
-- total = Valor total + IPI + Frete - Desconto. Reenvio da mesma nota substitui a anterior.
create or replace function public.importar_vendas_bling(p_linhas jsonb, p_arquivo text default null)
returns jsonb language plpgsql security invoker set search_path = public as $$
declare
  v_upload bigint;
  v_lidas int := jsonb_array_length(p_linhas);
  v_import int;
  v_removidas jsonb;
  v_sem_canal text[];
begin
  if not public.pode_editar() then
    raise exception 'Sem permissão para importar dados';
  end if;

  create temp table _l on commit drop as
  select
    nullif(regexp_replace(r ->> 'Número', '\D', '', 'g'), '')::int            as numero,
    btrim(r ->> 'Série')                                                    as serie,
    btrim(r ->> 'Código')                                                   as codigo,
    to_timestamp(btrim(r ->> 'Data de emissão'),
      case when length(btrim(r ->> 'Data de emissão')) > 16
           then 'DD/MM/YYYY HH24:MI:SS' else 'DD/MM/YYYY HH24:MI' end)::timestamp as data_emissao,
    btrim(r ->> 'Situação')                                                 as situacao,
    btrim(r ->> 'Nome da Loja')                                             as loja,
    btrim(r ->> 'Nome')                                                     as cliente,
    r ->> 'UF' as uf, r ->> 'Descrição' as descricao, r ->> 'Unidade' as unidade,
    num_br(r ->> 'Preço de custo') as preco_custo, num_br(r ->> 'Quantidade') as quantidade,
    num_br(r ->> 'Valor unitário') as valor_unitario, num_br(r ->> 'Valor total') as valor_total,
    num_br(r ->> 'Base IPI') as base_ipi, num_br(r ->> 'IPI') as ipi,
    num_br(r ->> 'Frete') as frete, num_br(r ->> 'Desconto') as desconto,
    r ->> 'Razão Social' as razao_social, r ->> 'CNPJ' as cnpj,
    r ->> 'UF - Unidade de Negócio' as uf_unidade, num_br(r ->> 'ISS') as iss,
    case
      when btrim(r ->> 'Situação') ilike 'cancelada'                 then 'Cancelada'
      when coalesce(btrim(r ->> 'Nome da Loja'), '') in ('', '-')     then 'Loja "-"'
      when (r ->> 'Nome') ~* '(amazon|pulz)'                          then 'Cliente AMAZON/PULZ'
    end as motivo_remocao
  from jsonb_array_elements(p_linhas) r;

  select coalesce(jsonb_object_agg(motivo_remocao, n), '{}'::jsonb) into v_removidas
  from (select motivo_remocao, count(*) n from _l where motivo_remocao is not null group by 1) x;

  select array_agg(distinct loja) into v_sem_canal
  from _l where motivo_remocao is null and public.canal_da_loja(loja, razao_social) is null;
  if v_sem_canal is not null then
    raise exception 'Loja(s) sem canal configurado: %. Cadastre em mapa_lojas_bling.', array_to_string(v_sem_canal, ', ');
  end if;

  insert into uploads (tipo, arquivo, linhas_lidas, linhas_removidas)
  values ('vendas_bling', p_arquivo, v_lidas, v_removidas) returning id into v_upload;

  -- Notas canceladas depois de importadas saem da base
  delete from vendas_itens v using _l l
  where l.motivo_remocao = 'Cancelada' and v.numero = l.numero and v.serie = l.serie;

  insert into vendas_itens (numero, serie, codigo, data_emissao, situacao, loja_bling, canal, cliente, uf,
    descricao, unidade, preco_custo, quantidade, valor_unitario, valor_total, base_ipi, ipi, frete, desconto,
    razao_social, cnpj, uf_unidade, iss, upload_id)
  select numero, serie, codigo, data_emissao, situacao, loja, canal_da_loja(loja, razao_social), cliente, uf,
    descricao, unidade, preco_custo, quantidade, valor_unitario, valor_total, base_ipi, ipi, frete, desconto,
    razao_social, cnpj, uf_unidade, iss, v_upload
  from _l where motivo_remocao is null
  on conflict (numero, serie, codigo) do update set
    data_emissao = excluded.data_emissao, situacao = excluded.situacao, loja_bling = excluded.loja_bling,
    canal = excluded.canal, cliente = excluded.cliente, uf = excluded.uf, descricao = excluded.descricao,
    unidade = excluded.unidade, preco_custo = excluded.preco_custo, quantidade = excluded.quantidade,
    valor_unitario = excluded.valor_unitario, valor_total = excluded.valor_total, base_ipi = excluded.base_ipi,
    ipi = excluded.ipi, frete = excluded.frete, desconto = excluded.desconto, razao_social = excluded.razao_social,
    cnpj = excluded.cnpj, uf_unidade = excluded.uf_unidade, iss = excluded.iss, upload_id = excluded.upload_id;
  get diagnostics v_import = row_count;

  update uploads set linhas_importadas = v_import,
    data_referencia = coalesce((select max(data_emissao)::date from _l), current_date)
  where id = v_upload;

  return jsonb_build_object('upload_id', v_upload, 'lidas', v_lidas, 'importadas', v_import, 'removidas', v_removidas);
end $$;

-- ---------- Estoque Bling (CSV de saldo) ----------
create or replace function public.importar_estoque_bling(p_linhas jsonb, p_data date default current_date, p_arquivo text default null)
returns jsonb language plpgsql security invoker set search_path = public as $$
declare v_upload bigint; v_n int;
begin
  if not public.pode_editar() then raise exception 'Sem permissão para importar dados'; end if;
  delete from estoque_bling where data_referencia = p_data;   -- reenvio do dia substitui
  insert into uploads (tipo, arquivo, data_referencia, linhas_lidas)
  values ('estoque_bling', p_arquivo, p_data, jsonb_array_length(p_linhas)) returning id into v_upload;

  insert into estoque_bling (data_referencia, codigo, gtin, produto, unidade, quantidade, data_ultima_venda, upload_id)
  select p_data, nullif(btrim(r ->> 'Código'), ''), r ->> 'GTIN/EAN', r ->> 'Produto', r ->> 'Unidade',
         num_br(r ->> 'Quantidade'),
         case when x.v ~ '^\d{2}/\d{2}/\d{4}$' then to_date(x.v, 'DD/MM/YYYY') end,
         v_upload
  from jsonb_array_elements(p_linhas) r
  cross join lateral (
    -- a coluna se chama "Data última venda antes de dd/mm/aaaa": pega pelo prefixo
    select value #>> '{}' as v from jsonb_each(r) where key ilike 'Data última venda%' limit 1
  ) x;
  get diagnostics v_n = row_count;
  update uploads set linhas_importadas = v_n where id = v_upload;
  return jsonb_build_object('upload_id', v_upload, 'importadas', v_n);
end $$;

-- ---------- Estoque Microvix ----------
-- O site extrai as linhas do .xls (HTML) e envia: codigo, nome, referencia, tipo_produto, empresa, saldo
create or replace function public.importar_estoque_microvix(p_linhas jsonb, p_data date default current_date, p_arquivo text default null)
returns jsonb language plpgsql security invoker set search_path = public as $$
declare v_upload bigint; v_n int;
begin
  if not public.pode_editar() then raise exception 'Sem permissão para importar dados'; end if;
  delete from estoque_microvix where data_referencia = p_data;
  insert into uploads (tipo, arquivo, data_referencia, linhas_lidas)
  values ('estoque_microvix', p_arquivo, p_data, jsonb_array_length(p_linhas)) returning id into v_upload;

  insert into estoque_microvix (data_referencia, codigo, nome, referencia, tipo_produto, empresa, saldo, upload_id)
  select p_data, btrim(r ->> 'codigo'), r ->> 'nome', r ->> 'referencia', r ->> 'tipo_produto', r ->> 'empresa',
         num_br(r ->> 'saldo'), v_upload
  from jsonb_array_elements(p_linhas) r
  on conflict (data_referencia, codigo) do update set saldo = estoque_microvix.saldo + excluded.saldo;
  get diagnostics v_n = row_count;
  update uploads set linhas_importadas = v_n where id = v_upload;
  return jsonb_build_object('upload_id', v_upload, 'importadas', v_n);
end $$;

-- >>> supabase/migrations/20261214000004_relatorios.sql
-- =====================================================================
-- Visões para os painéis (vendas/faturamento e reposição)
-- =====================================================================

-- Faturamento por dia e canal
create or replace view public.v_faturamento_diario with (security_invoker = true) as
select data_emissao::date as dia, canal,
       count(distinct (numero, serie)) as pedidos,
       sum(quantidade)                 as unidades,
       sum(total)                      as faturamento,
       sum(preco_custo * quantidade)   as custo
from public.vendas_itens
group by 1, 2;

-- Um pedido por linha (soma dos itens da nota)
create or replace view public.v_pedidos with (security_invoker = true) as
select numero, serie, min(data_emissao) as data_emissao, min(canal) as canal, min(cliente) as cliente,
       min(uf) as uf, count(*) as itens, sum(quantidade) as unidades, sum(total) as valor_total_pedido
from public.vendas_itens
group by numero, serie;

-- Vendas por produto
create or replace view public.v_vendas_produto with (security_invoker = true) as
select codigo, max(descricao) as descricao, canal, data_emissao::date as dia,
       sum(quantidade) as unidades, sum(total) as faturamento
from public.vendas_itens
group by codigo, canal, data_emissao::date;

-- Reposição: Bling -> até estoque_maximo_sku, só SKU com venda nos últimos N meses,
-- e só se o Microvix cobre a quantidade completa (regras de 14/12/2026)
create or replace view public.v_reposicao with (security_invoker = true) as
with p as (
  select (select valor from public.parametros where chave = 'estoque_maximo_sku')     as maximo,
         (select valor from public.parametros where chave = 'meses_venda_reposicao')  as meses
), b as (
  select * from public.estoque_bling
  where data_referencia = (select max(data_referencia) from public.estoque_bling)
), m as (
  select * from public.estoque_microvix
  where data_referencia = (select max(data_referencia) from public.estoque_microvix)
)
select b.codigo, b.produto, m.tipo_produto, b.quantidade as saldo_bling, b.data_ultima_venda,
       p.maximo - b.quantidade as necessario,
       coalesce(m.saldo, 0)    as saldo_microvix,
       case when coalesce(m.saldo, 0) >= p.maximo - b.quantidade then p.maximo - b.quantidade else 0 end as transferir,
       case when m.codigo is null then 'Sem saldo no Microvix'
            when m.saldo < p.maximo - b.quantidade then 'Saldo insuficiente no Microvix'
            else 'Repor' end as status,
       b.data_referencia
from b cross join p
left join m on m.codigo = b.codigo
where b.codigo is not null
  and b.quantidade < p.maximo
  and b.data_ultima_venda >= (b.data_referencia - make_interval(months => p.meses::int))::date;

-- >>> supabase/migrations/20261214000005_seguranca.sql
-- =====================================================================
-- Segurança por linha (RLS): todos logados e ativos leem; admin/editor escrevem;
-- só admin gerencia usuários, canais e parâmetros.
-- =====================================================================
alter table public.perfis            enable row level security;
alter table public.canais            enable row level security;
alter table public.mapa_lojas_bling  enable row level security;
alter table public.parametros        enable row level security;
alter table public.uploads           enable row level security;
alter table public.vendas_itens      enable row level security;
alter table public.estoque_bling     enable row level security;
alter table public.estoque_microvix  enable row level security;

-- Perfis
create policy "ver o próprio perfil ou admin vê todos" on public.perfis
  for select to authenticated using (id = auth.uid() or public.eh_admin());
create policy "admin altera perfis" on public.perfis
  for update to authenticated using (public.eh_admin()) with check (public.eh_admin());

-- Leitura geral para usuários ativos
do $$
declare t text;
begin
  foreach t in array array['canais','mapa_lojas_bling','parametros','uploads','vendas_itens','estoque_bling','estoque_microvix'] loop
    execute format('create policy "ler (usuário ativo)" on public.%I for select to authenticated using (public.meu_papel() is not null)', t);
  end loop;
  foreach t in array array['uploads','vendas_itens','estoque_bling','estoque_microvix'] loop
    execute format('create policy "editor/admin escrevem" on public.%I for all to authenticated using (public.pode_editar()) with check (public.pode_editar())', t);
  end loop;
  foreach t in array array['canais','mapa_lojas_bling','parametros'] loop
    execute format('create policy "admin configura" on public.%I for all to authenticated using (public.eh_admin()) with check (public.eh_admin())', t);
  end loop;
end $$;

-- Ninguém anônimo acessa nada
revoke all on all tables in schema public from anon;

-- >>> supabase/migrations/20261215000006_ajustes_seguranca.sql
-- Ajustes apontados pelo Security Advisor do Supabase
alter function public.num_br(text) set search_path = public;
alter function public.canal_da_loja(text, text) set search_path = public;

-- Visitantes sem login não executam nenhuma função do sistema
revoke execute on function public.meu_papel(), public.pode_editar(), public.eh_admin(),
  public.criar_perfil_novo_usuario() from public, anon;
-- A função do gatilho de cadastro não deve ser chamada pela API
revoke execute on function public.criar_perfil_novo_usuario() from authenticated;
revoke execute on function public.importar_vendas_bling(jsonb, text),
  public.importar_estoque_bling(jsonb, date, text),
  public.importar_estoque_microvix(jsonb, date, text) from public, anon;
grant execute on function public.meu_papel(), public.pode_editar(), public.eh_admin() to authenticated;
grant execute on function public.importar_vendas_bling(jsonb, text),
  public.importar_estoque_bling(jsonb, date, text),
  public.importar_estoque_microvix(jsonb, date, text) to authenticated;

-- >>> supabase/migrations/20261215000007_painel.sql
-- =====================================================================
-- Funções do painel de vendas: tudo num só chamado, filtrando por período,
-- canais e UFs. Respeita a segurança por linha (security invoker).
-- =====================================================================
create or replace function public.painel_vendas(
  p_inicio date, p_fim date, p_canais text[] default null, p_ufs text[] default null
) returns jsonb
language sql stable security invoker set search_path = public as $$
with base as (
  select * from vendas_itens
  where data_emissao >= p_inicio and data_emissao < p_fim + 1
    and (p_canais is null or canal = any (p_canais))
    and (p_ufs is null or uf = any (p_ufs))
),
dias as (select greatest(p_fim - p_inicio + 1, 1) as n),
anterior as (   -- mesmo número de dias imediatamente antes, para comparação
  select coalesce(sum(total), 0) fat, count(distinct (numero, serie)) ped
  from vendas_itens, dias
  where data_emissao >= p_inicio - dias.n and data_emissao < p_inicio
    and (p_canais is null or canal = any (p_canais))
    and (p_ufs is null or uf = any (p_ufs))
)
select jsonb_build_object(
  'kpis', (select jsonb_build_object(
      'faturamento', coalesce(sum(total), 0),
      'pedidos', count(distinct (numero, serie)),
      'unidades', coalesce(sum(quantidade), 0),
      'custo', coalesce(sum(preco_custo * quantidade), 0),
      'faturamento_anterior', (select fat from anterior),
      'pedidos_anterior', (select ped from anterior)) from base),
  'por_dia', (select coalesce(jsonb_agg(x order by x.dia), '[]') from (
      select data_emissao::date dia, sum(total) faturamento, count(distinct (numero, serie)) pedidos
      from base group by 1) x),
  'por_canal', (select coalesce(jsonb_agg(x order by x.faturamento desc), '[]') from (
      select canal, sum(total) faturamento, count(distinct (numero, serie)) pedidos, sum(quantidade) unidades
      from base group by 1) x),
  'por_uf', (select coalesce(jsonb_agg(x order by x.faturamento desc), '[]') from (
      select coalesce(uf, '-') uf, sum(total) faturamento, count(distinct (numero, serie)) pedidos
      from base group by 1) x),
  'top_produtos', (select coalesce(jsonb_agg(x order by x.faturamento desc), '[]') from (
      select codigo, max(descricao) descricao, sum(quantidade) unidades, sum(total) faturamento
      from base group by 1 order by sum(total) desc limit 15) x),
  'periodo_dados', (select jsonb_build_object('min', min(data_emissao)::date, 'max', max(data_emissao)::date) from vendas_itens)
)
$$;

-- Pedidos do período (para a tabela detalhada)
create or replace function public.lista_pedidos(
  p_inicio date, p_fim date, p_canais text[] default null, p_ufs text[] default null, p_limite int default 500
) returns setof public.v_pedidos
language sql stable security invoker set search_path = public as $$
  select * from v_pedidos
  where data_emissao >= p_inicio and data_emissao < p_fim + 1
    and (p_canais is null or canal = any (p_canais))
    and (p_ufs is null or uf = any (p_ufs))
  order by data_emissao desc limit p_limite
$$;

-- Admin altera papel/ativo de outros usuários
create or replace function public.definir_papel(p_usuario uuid, p_papel public.papel_usuario, p_ativo boolean default true)
returns void language plpgsql security invoker set search_path = public as $$
begin
  if not public.eh_admin() then raise exception 'Apenas administradores'; end if;
  if p_usuario = auth.uid() and (p_papel <> 'admin' or not p_ativo) then
    raise exception 'Você não pode remover seu próprio acesso de admin';
  end if;
  update perfis set papel = p_papel, ativo = p_ativo where id = p_usuario;
end $$;

revoke execute on function public.painel_vendas(date, date, text[], text[]),
  public.lista_pedidos(date, date, text[], text[], int),
  public.definir_papel(uuid, public.papel_usuario, boolean) from public, anon;
grant execute on function public.painel_vendas(date, date, text[], text[]),
  public.lista_pedidos(date, date, text[], text[], int),
  public.definir_papel(uuid, public.papel_usuario, boolean) to authenticated;

-- >>> supabase/migrations/20261215000008_novos_usuarios_inativos.sql
-- Novos cadastros entram INATIVOS (sem acesso aos dados) até um admin liberar.
-- O primeiro usuário do sistema continua virando admin ativo.
create or replace function public.criar_perfil_novo_usuario()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_primeiro boolean := not exists (select 1 from public.perfis);
begin
  insert into public.perfis (id, email, nome, papel, ativo)
  values (
    new.id, new.email,
    coalesce(new.raw_user_meta_data ->> 'nome', split_part(new.email, '@', 1)),
    (case when v_primeiro then 'admin' else 'visualizador' end)::public.papel_usuario,
    v_primeiro
  );
  return new;
end $$;
revoke execute on function public.criar_perfil_novo_usuario() from public, anon, authenticated;

-- O próprio usuário (mesmo inativo) precisa ver o seu perfil para o site mostrar "aguardando liberação"
-- (a policy de perfis já permite id = auth.uid()).

-- >>> supabase/migrations/20261215000009_permissoes_authenticated.sql
-- O projeto do Supabase não concede acesso automático às tabelas novas para usuários logados.
-- Sem isso, o site não lê nem o próprio perfil (aparecia "Acesso pendente").
-- A segurança por linha (RLS) continua decidindo o que cada papel pode ver/alterar.
grant usage on schema public to authenticated;
grant select on all tables in schema public to authenticated;
grant insert, update, delete on public.uploads, public.vendas_itens, public.estoque_bling, public.estoque_microvix,
  public.canais, public.mapa_lojas_bling, public.parametros to authenticated;
grant update on public.perfis to authenticated;
grant usage, select on all sequences in schema public to authenticated;
alter default privileges in schema public grant select on tables to authenticated;
alter default privileges in schema public grant usage, select on sequences to authenticated;

-- >>> supabase/migrations/20261215000010_lojas_excluidas.sql
-- Lojas do Bling que não são venda ao cliente final (ex.: transferência para filial).
-- Notas dessas lojas são removidas na importação. Decisão do Gustavo em 15/12/2026: FILIAL ES.
create table public.lojas_excluidas (
  loja_bling text primary key,
  motivo     text
);
insert into public.lojas_excluidas values ('FILIAL ES', 'Transferência para filial');
alter table public.lojas_excluidas enable row level security;
create policy "ler (usuário ativo)" on public.lojas_excluidas for select to authenticated using (public.meu_papel() is not null);
create policy "admin configura" on public.lojas_excluidas for all to authenticated using (public.eh_admin()) with check (public.eh_admin());
grant select, insert, update, delete on public.lojas_excluidas to authenticated;
revoke all on public.lojas_excluidas from anon;

create or replace function public.importar_vendas_bling(p_linhas jsonb, p_arquivo text default null)
returns jsonb language plpgsql security invoker set search_path = public as $$
declare
  v_upload bigint;
  v_lidas int := jsonb_array_length(p_linhas);
  v_import int;
  v_removidas jsonb;
  v_sem_canal text[];
begin
  if not public.pode_editar() then
    raise exception 'Sem permissão para importar dados';
  end if;

  create temp table _l on commit drop as
  select
    nullif(regexp_replace(r ->> 'Número', '\D', '', 'g'), '')::int            as numero,
    btrim(r ->> 'Série')                                                    as serie,
    btrim(r ->> 'Código')                                                   as codigo,
    to_timestamp(btrim(r ->> 'Data de emissão'),
      case when length(btrim(r ->> 'Data de emissão')) > 16
           then 'DD/MM/YYYY HH24:MI:SS' else 'DD/MM/YYYY HH24:MI' end)::timestamp as data_emissao,
    btrim(r ->> 'Situação')                                                 as situacao,
    btrim(r ->> 'Nome da Loja')                                             as loja,
    btrim(r ->> 'Nome')                                                     as cliente,
    r ->> 'UF' as uf, r ->> 'Descrição' as descricao, r ->> 'Unidade' as unidade,
    num_br(r ->> 'Preço de custo') as preco_custo, num_br(r ->> 'Quantidade') as quantidade,
    num_br(r ->> 'Valor unitário') as valor_unitario, num_br(r ->> 'Valor total') as valor_total,
    num_br(r ->> 'Base IPI') as base_ipi, num_br(r ->> 'IPI') as ipi,
    num_br(r ->> 'Frete') as frete, num_br(r ->> 'Desconto') as desconto,
    r ->> 'Razão Social' as razao_social, r ->> 'CNPJ' as cnpj,
    r ->> 'UF - Unidade de Negócio' as uf_unidade, num_br(r ->> 'ISS') as iss,
    case
      when btrim(r ->> 'Situação') ilike 'cancelada'                 then 'Cancelada'
      when coalesce(btrim(r ->> 'Nome da Loja'), '') in ('', '-')     then 'Loja "-"'
      when exists (select 1 from public.lojas_excluidas e where e.loja_bling = btrim(r ->> 'Nome da Loja'))
                                                                      then 'Loja excluída (transferência)'
      when (r ->> 'Nome') ~* '(amazon|pulz)'                          then 'Cliente AMAZON/PULZ'
    end as motivo_remocao
  from jsonb_array_elements(p_linhas) r;

  select coalesce(jsonb_object_agg(motivo_remocao, n), '{}'::jsonb) into v_removidas
  from (select motivo_remocao, count(*) n from _l where motivo_remocao is not null group by 1) x;

  select array_agg(distinct loja) into v_sem_canal
  from _l where motivo_remocao is null and public.canal_da_loja(loja, razao_social) is null;
  if v_sem_canal is not null then
    raise exception 'Loja(s) sem canal configurado: %. Cadastre em mapa_lojas_bling.', array_to_string(v_sem_canal, ', ');
  end if;

  insert into uploads (tipo, arquivo, linhas_lidas, linhas_removidas)
  values ('vendas_bling', p_arquivo, v_lidas, v_removidas) returning id into v_upload;

  -- Notas canceladas depois de importadas saem da base
  delete from vendas_itens v using _l l
  where l.motivo_remocao = 'Cancelada' and v.numero = l.numero and v.serie = l.serie;

  insert into vendas_itens (numero, serie, codigo, data_emissao, situacao, loja_bling, canal, cliente, uf,
    descricao, unidade, preco_custo, quantidade, valor_unitario, valor_total, base_ipi, ipi, frete, desconto,
    razao_social, cnpj, uf_unidade, iss, upload_id)
  select numero, serie, codigo, data_emissao, situacao, loja, canal_da_loja(loja, razao_social), cliente, uf,
    descricao, unidade, preco_custo, quantidade, valor_unitario, valor_total, base_ipi, ipi, frete, desconto,
    razao_social, cnpj, uf_unidade, iss, v_upload
  from _l where motivo_remocao is null
  on conflict (numero, serie, codigo) do update set
    data_emissao = excluded.data_emissao, situacao = excluded.situacao, loja_bling = excluded.loja_bling,
    canal = excluded.canal, cliente = excluded.cliente, uf = excluded.uf, descricao = excluded.descricao,
    unidade = excluded.unidade, preco_custo = excluded.preco_custo, quantidade = excluded.quantidade,
    valor_unitario = excluded.valor_unitario, valor_total = excluded.valor_total, base_ipi = excluded.base_ipi,
    ipi = excluded.ipi, frete = excluded.frete, desconto = excluded.desconto, razao_social = excluded.razao_social,
    cnpj = excluded.cnpj, uf_unidade = excluded.uf_unidade, iss = excluded.iss, upload_id = excluded.upload_id;
  get diagnostics v_import = row_count;

  update uploads set linhas_importadas = v_import,
    data_referencia = coalesce((select max(data_emissao)::date from _l), current_date)
  where id = v_upload;

  return jsonb_build_object('upload_id', v_upload, 'lidas', v_lidas, 'importadas', v_import, 'removidas', v_removidas);
end $$;


-- >>> supabase/migrations/20261215000011_historico.sql
-- =====================================================================
-- Histórico de vendas (planilha VENDAS E-COMMERCE, aba DADOS, dez/2020 em diante)
-- Decisão do Gustavo em 15/12/2026: importar o histórico; nov/2026 em diante segue do Bling.
-- - A planilha não tem Série: a nota é identificada por Número + data/hora de emissão,
--   gravadas como serie = 'H' || AAAAMMDDHHMISS.
-- - O valor da linha segue a coluna "Valor Final" da planilha (critério do Gustavo).
-- - Sem custo nem UF do cliente no histórico: preco_custo e uf ficam nulos.
-- - Só entram linhas ANTERIORES à primeira nota importada do Bling (evita duplicar).
-- =====================================================================
alter type public.tipo_upload add value if not exists 'vendas_historico';

-- Lojas que só existem no histórico viram canais próprios (podem ser agrupadas depois)
insert into public.canais (nome, ordem) values
  ('Amazon FBA Onsite', 65), ('POPSOCKETS', 110), ('B2W', 120), ('OLIST', 130),
  ('SITE MOBIFANS', 140), ('ML FLEX', 150), ('KABUM', 160), ('Shopee - Pikki', 170),
  ('Shopee - Customic', 180), ('CARREFOUR', 190), ('SÃO PAULO', 200), ('LOJA CUSTOMIC', 210)
on conflict (nome) do nothing;

-- p_linhas: [{numero, emissao 'AAAA-MM-DD HH:MI:SS', loja, codigo, descricao, unidade, quantidade,
--             valor_unitario, valor_total, base_ipi, ipi, frete, desconto, valor_final, razao_social, cnpj, uf_unidade}]
-- (linhas repetidas da mesma nota e SKU já chegam somadas pelo site)
create or replace function public.importar_historico_vendas(
  p_linhas jsonb, p_upload bigint default null, p_arquivo text default null
) returns jsonb language plpgsql security invoker set search_path = public as $$
declare
  v_upload bigint := p_upload;
  v_corte  date;
  v_lidas  int := jsonb_array_length(p_linhas);
  v_import int;
  v_fora   int;
  v_sem_canal text[];
begin
  if not public.pode_editar() then
    raise exception 'Sem permissão para importar dados';
  end if;

  select min(data_emissao)::date into v_corte from vendas_itens where serie !~ '^H';

  create temp table _h on commit drop as
  select
    (r ->> 'numero')::int                                as numero,
    (r ->> 'emissao')::timestamp                         as data_emissao,
    btrim(r ->> 'loja')                                  as loja,
    btrim(r ->> 'codigo')                                as codigo,
    r ->> 'descricao' as descricao, r ->> 'unidade' as unidade,
    coalesce((r ->> 'quantidade')::numeric, 0)           as quantidade,
    coalesce((r ->> 'valor_unitario')::numeric, 0)       as valor_unitario,
    coalesce((r ->> 'valor_total')::numeric, 0)          as valor_total,
    coalesce((r ->> 'base_ipi')::numeric, 0)             as base_ipi,
    coalesce((r ->> 'ipi')::numeric, 0)                  as ipi,
    coalesce((r ->> 'frete')::numeric, 0)                as frete,
    coalesce((r ->> 'desconto')::numeric, 0)             as desconto,
    (r ->> 'valor_final')::numeric                       as valor_final,
    nullif(btrim(r ->> 'razao_social'), '') as razao_social, nullif(btrim(r ->> 'cnpj'), '') as cnpj,
    nullif(btrim(r ->> 'uf_unidade'), '') as uf_unidade
  from jsonb_array_elements(p_linhas) r;

  -- Arredonda como a coluna gravada e faz o total bater com o "Valor Final" da planilha.
  -- Em ~300 linhas antigas o desconto foi somado (era IPI); nesses casos vira IPI.
  update _h set valor_total = round(valor_total, 2), ipi = round(ipi, 2), frete = round(frete, 2),
    desconto = round(desconto, 2), base_ipi = round(base_ipi, 2), valor_unitario = round(valor_unitario, 2),
    valor_final = round(valor_final, 2);
  update _h set ipi = ipi + desconto, desconto = 0
  where valor_final is not null and desconto <> 0
    and abs(valor_final - (valor_total + ipi + frete + desconto)) < 0.005;
  update _h set ipi = ipi + (valor_final - (valor_total + ipi + frete - desconto))
  where valor_final is not null and valor_final <> valor_total + ipi + frete - desconto;

  select count(*) into v_fora from _h where v_corte is not null and data_emissao >= v_corte;
  delete from _h where v_corte is not null and data_emissao >= v_corte;

  select array_agg(distinct loja) into v_sem_canal from _h h
  where coalesce(public.canal_da_loja(h.loja, ''), (select c.nome from canais c where c.nome = h.loja)) is null;
  if v_sem_canal is not null then
    raise exception 'Loja(s) do histórico sem canal: %. Cadastre o canal antes.', array_to_string(v_sem_canal, ', ');
  end if;

  if v_upload is null then
    insert into uploads (tipo, arquivo, linhas_lidas, linhas_importadas, linhas_removidas, data_referencia)
    values ('vendas_historico', p_arquivo, 0, 0, '{}'::jsonb, current_date) returning id into v_upload;
  end if;

  insert into vendas_itens (numero, serie, codigo, data_emissao, situacao, loja_bling, canal, cliente, uf,
    descricao, unidade, preco_custo, quantidade, valor_unitario, valor_total, base_ipi, ipi, frete, desconto,
    razao_social, cnpj, uf_unidade, iss, upload_id)
  select numero, 'H' || to_char(data_emissao, 'YYYYMMDDHH24MISS'), codigo, data_emissao, 'Histórico', loja,
    coalesce(public.canal_da_loja(loja, ''), loja), null, null,
    descricao, unidade, null, quantidade, valor_unitario, valor_total, base_ipi, ipi, frete, desconto,
    razao_social, cnpj, uf_unidade, 0, v_upload
  from _h
  on conflict (numero, serie, codigo) do update set
    data_emissao = excluded.data_emissao, loja_bling = excluded.loja_bling, canal = excluded.canal,
    descricao = excluded.descricao, unidade = excluded.unidade, quantidade = excluded.quantidade,
    valor_unitario = excluded.valor_unitario, valor_total = excluded.valor_total, base_ipi = excluded.base_ipi,
    ipi = excluded.ipi, frete = excluded.frete, desconto = excluded.desconto, razao_social = excluded.razao_social,
    cnpj = excluded.cnpj, uf_unidade = excluded.uf_unidade, upload_id = excluded.upload_id;
  get diagnostics v_import = row_count;

  update uploads set linhas_lidas = coalesce(linhas_lidas, 0) + v_lidas,
    linhas_importadas = coalesce(linhas_importadas, 0) + v_import,
    linhas_removidas = jsonb_build_object('Período já vindo do Bling',
      coalesce((linhas_removidas ->> 'Período já vindo do Bling')::int, 0) + v_fora),
    data_referencia = greatest(data_referencia, coalesce((select max(data_emissao)::date from _h), data_referencia))
  where id = v_upload;

  return jsonb_build_object('upload_id', v_upload, 'lidas', v_lidas, 'importadas', v_import,
    'fora_do_periodo', v_fora, 'corte', v_corte);
end $$;

revoke execute on function public.importar_historico_vendas(jsonb, bigint, text) from public, anon;
grant execute on function public.importar_historico_vendas(jsonb, bigint, text) to authenticated;

-- Painel: períodos longos agrupam por mês; margem só sobre vendas que têm custo
create or replace function public.painel_vendas(
  p_inicio date, p_fim date, p_canais text[] default null, p_ufs text[] default null
) returns jsonb
language sql stable security invoker set search_path = public as $$
with base as (
  select * from vendas_itens
  where data_emissao >= p_inicio and data_emissao < p_fim + 1
    and (p_canais is null or canal = any (p_canais))
    and (p_ufs is null or uf = any (p_ufs))
),
dias as (select greatest(p_fim - p_inicio + 1, 1) as n),
anterior as (   -- mesmo número de dias imediatamente antes, para comparação
  select coalesce(sum(total), 0) fat, count(distinct (numero, serie)) ped
  from vendas_itens, dias
  where data_emissao >= p_inicio - dias.n and data_emissao < p_inicio
    and (p_canais is null or canal = any (p_canais))
    and (p_ufs is null or uf = any (p_ufs))
),
grade as (select case when p_fim - p_inicio > 92 then 'mes' else 'dia' end as g)
select jsonb_build_object(
  'kpis', (select jsonb_build_object(
      'faturamento', coalesce(sum(total), 0),
      'pedidos', count(distinct (numero, serie)),
      'unidades', coalesce(sum(quantidade), 0),
      'custo', coalesce(sum(preco_custo * quantidade), 0),
      'faturamento_com_custo', coalesce(sum(total) filter (where preco_custo is not null), 0),
      'faturamento_anterior', (select fat from anterior),
      'pedidos_anterior', (select ped from anterior)) from base),
  'agrupamento', (select g from grade),
  'por_dia', (select coalesce(jsonb_agg(x order by x.dia), '[]') from (
      select case when (select g from grade) = 'mes' then date_trunc('month', data_emissao)::date
                  else data_emissao::date end dia,
             sum(total) faturamento, count(distinct (numero, serie)) pedidos
      from base group by 1) x),
  'por_canal', (select coalesce(jsonb_agg(x order by x.faturamento desc), '[]') from (
      select canal, sum(total) faturamento, count(distinct (numero, serie)) pedidos, sum(quantidade) unidades
      from base group by 1) x),
  'por_uf', (select coalesce(jsonb_agg(x order by x.faturamento desc), '[]') from (
      select coalesce(uf, '-') uf, sum(total) faturamento, count(distinct (numero, serie)) pedidos
      from base group by 1) x),
  'top_produtos', (select coalesce(jsonb_agg(x order by x.faturamento desc), '[]') from (
      select codigo, max(descricao) descricao, sum(quantidade) unidades, sum(total) faturamento
      from base group by 1 order by sum(total) desc limit 15) x),
  'periodo_dados', (select jsonb_build_object('min', min(data_emissao)::date, 'max', max(data_emissao)::date) from vendas_itens)
)
$$;

-- >>> supabase/migrations/20261218000012_historico_where.sql
-- Correção: no Supabase a extensão pg_safeupdate recusa UPDATE sem WHERE vindo da API.
-- A função de histórico tinha um UPDATE sem filtro na tabela temporária; agora usa "where true".
create or replace function public.importar_historico_vendas(
  p_linhas jsonb, p_upload bigint default null, p_arquivo text default null
) returns jsonb language plpgsql security invoker set search_path = public as $$
declare
  v_upload bigint := p_upload;
  v_corte  date;
  v_lidas  int := jsonb_array_length(p_linhas);
  v_import int;
  v_fora   int;
  v_sem_canal text[];
begin
  if not public.pode_editar() then
    raise exception 'Sem permissão para importar dados';
  end if;

  select min(data_emissao)::date into v_corte from vendas_itens where serie !~ '^H';

  create temp table _h on commit drop as
  select
    (r ->> 'numero')::int                                as numero,
    (r ->> 'emissao')::timestamp                         as data_emissao,
    btrim(r ->> 'loja')                                  as loja,
    btrim(r ->> 'codigo')                                as codigo,
    r ->> 'descricao' as descricao, r ->> 'unidade' as unidade,
    coalesce((r ->> 'quantidade')::numeric, 0)           as quantidade,
    coalesce((r ->> 'valor_unitario')::numeric, 0)       as valor_unitario,
    coalesce((r ->> 'valor_total')::numeric, 0)          as valor_total,
    coalesce((r ->> 'base_ipi')::numeric, 0)             as base_ipi,
    coalesce((r ->> 'ipi')::numeric, 0)                  as ipi,
    coalesce((r ->> 'frete')::numeric, 0)                as frete,
    coalesce((r ->> 'desconto')::numeric, 0)             as desconto,
    (r ->> 'valor_final')::numeric                       as valor_final,
    nullif(btrim(r ->> 'razao_social'), '') as razao_social, nullif(btrim(r ->> 'cnpj'), '') as cnpj,
    nullif(btrim(r ->> 'uf_unidade'), '') as uf_unidade
  from jsonb_array_elements(p_linhas) r;

  -- Arredonda como a coluna gravada e faz o total bater com o "Valor Final" da planilha.
  -- Em ~300 linhas antigas o desconto foi somado (era IPI); nesses casos vira IPI.
  update _h set valor_total = round(valor_total, 2), ipi = round(ipi, 2), frete = round(frete, 2),
    desconto = round(desconto, 2), base_ipi = round(base_ipi, 2), valor_unitario = round(valor_unitario, 2),
    valor_final = round(valor_final, 2)
  where true;   -- o Supabase (pg_safeupdate) recusa UPDATE sem WHERE
  update _h set ipi = ipi + desconto, desconto = 0
  where valor_final is not null and desconto <> 0
    and abs(valor_final - (valor_total + ipi + frete + desconto)) < 0.005;
  update _h set ipi = ipi + (valor_final - (valor_total + ipi + frete - desconto))
  where valor_final is not null and valor_final <> valor_total + ipi + frete - desconto;

  select count(*) into v_fora from _h where v_corte is not null and data_emissao >= v_corte;
  delete from _h where v_corte is not null and data_emissao >= v_corte;

  select array_agg(distinct loja) into v_sem_canal from _h h
  where coalesce(public.canal_da_loja(h.loja, ''), (select c.nome from canais c where c.nome = h.loja)) is null;
  if v_sem_canal is not null then
    raise exception 'Loja(s) do histórico sem canal: %. Cadastre o canal antes.', array_to_string(v_sem_canal, ', ');
  end if;

  if v_upload is null then
    insert into uploads (tipo, arquivo, linhas_lidas, linhas_importadas, linhas_removidas, data_referencia)
    values ('vendas_historico', p_arquivo, 0, 0, '{}'::jsonb, current_date) returning id into v_upload;
  end if;

  insert into vendas_itens (numero, serie, codigo, data_emissao, situacao, loja_bling, canal, cliente, uf,
    descricao, unidade, preco_custo, quantidade, valor_unitario, valor_total, base_ipi, ipi, frete, desconto,
    razao_social, cnpj, uf_unidade, iss, upload_id)
  select numero, 'H' || to_char(data_emissao, 'YYYYMMDDHH24MISS'), codigo, data_emissao, 'Histórico', loja,
    coalesce(public.canal_da_loja(loja, ''), loja), null, null,
    descricao, unidade, null, quantidade, valor_unitario, valor_total, base_ipi, ipi, frete, desconto,
    razao_social, cnpj, uf_unidade, 0, v_upload
  from _h
  on conflict (numero, serie, codigo) do update set
    data_emissao = excluded.data_emissao, loja_bling = excluded.loja_bling, canal = excluded.canal,
    descricao = excluded.descricao, unidade = excluded.unidade, quantidade = excluded.quantidade,
    valor_unitario = excluded.valor_unitario, valor_total = excluded.valor_total, base_ipi = excluded.base_ipi,
    ipi = excluded.ipi, frete = excluded.frete, desconto = excluded.desconto, razao_social = excluded.razao_social,
    cnpj = excluded.cnpj, uf_unidade = excluded.uf_unidade, upload_id = excluded.upload_id;
  get diagnostics v_import = row_count;

  update uploads set linhas_lidas = coalesce(linhas_lidas, 0) + v_lidas,
    linhas_importadas = coalesce(linhas_importadas, 0) + v_import,
    linhas_removidas = jsonb_build_object('Período já vindo do Bling',
      coalesce((linhas_removidas ->> 'Período já vindo do Bling')::int, 0) + v_fora),
    data_referencia = greatest(data_referencia, coalesce((select max(data_emissao)::date from _h), data_referencia))
  where id = v_upload;

  return jsonb_build_object('upload_id', v_upload, 'lidas', v_lidas, 'importadas', v_import,
    'fora_do_periodo', v_fora, 'corte', v_corte);
end $$;

-- >>> supabase/migrations/20261223000013_adm_principal.sql
-- Adm principal: conta única acima dos administradores.
-- Administradores cuidam de editores e visualizadores e podem criar ou promover administradores.
-- Só o Adm principal troca a senha, bloqueia ou rebaixa um administrador, e ninguém altera o acesso dele.

alter table public.perfis add column principal boolean not null default false;
alter table public.perfis add constraint principal_e_admin_ativo check (not principal or (papel = 'admin' and ativo));
create unique index perfis_um_principal on public.perfis (principal) where principal;
comment on column public.perfis.principal is 'Adm principal (só um). Definido por SQL; não muda pelo site.';

-- O administrador mais antigo é o dono do sistema
update public.perfis set principal = true
where id = (select id from public.perfis where papel = 'admin' and ativo order by criado_em limit 1);

create or replace function public.eh_principal()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.perfis where id = auth.uid() and ativo and principal)
$$;

-- Fica no banco (e não só no site) para valer também em chamadas diretas à API
create or replace function public.proteger_perfis()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;  -- manutenção pelo SQL Editor
  if new.id <> old.id or new.principal <> old.principal then
    raise exception 'Esse dado não pode ser alterado pelo site';
  end if;
  if old.principal and (new.papel <> old.papel or new.ativo <> old.ativo) then
    raise exception 'O acesso do Adm principal não pode ser alterado';
  end if;
  if old.papel = 'admin' and new is distinct from old and not public.eh_principal() then
    raise exception 'Só o Adm principal pode alterar um administrador';
  end if;
  return new;
end $$;

create trigger ao_alterar_perfil
  before update on public.perfis
  for each row execute function public.proteger_perfis();

-- Usada pela Edge Function alterar-senha, chamada em nome de quem está logado
create or replace function public.pode_alterar_senha(p_usuario uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.eh_admin() and exists (
    select 1 from public.perfis
    where id = p_usuario and id <> auth.uid() and not principal
      and (papel <> 'admin' or public.eh_principal())
  )
$$;

-- Numa instalação nova, o primeiro usuário já nasce Adm principal
create or replace function public.criar_perfil_novo_usuario()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_primeiro boolean := not exists (select 1 from public.perfis);
begin
  insert into public.perfis (id, email, nome, papel, ativo, principal)
  values (
    new.id, new.email,
    coalesce(new.raw_user_meta_data ->> 'nome', split_part(new.email, '@', 1)),
    (case when v_primeiro then 'admin' else 'visualizador' end)::public.papel_usuario,
    v_primeiro, v_primeiro
  );
  return new;
end $$;

revoke execute on function public.eh_principal(), public.pode_alterar_senha(uuid), public.proteger_perfis(),
  public.criar_perfil_novo_usuario() from public, anon, authenticated;
grant execute on function public.eh_principal(), public.pode_alterar_senha(uuid) to authenticated;

-- >>> supabase/migrations/20261223000014_vendas_recentes_reposicao.sql
-- Reposição: unidades vendidas nos últimos 90 e 30 dias por SKU (pedido do Gustavo em 23/12/2026).
-- Os dias contam até a data do estoque Bling, incluindo ela.
-- Somam todos os canais, inclusive FULL e Amazon FBA (decisão do Gustavo em 23/12/2026).
create or replace view public.v_reposicao with (security_invoker = true) as
with p as (
  select (select valor from public.parametros where chave = 'estoque_maximo_sku')     as maximo,
         (select valor from public.parametros where chave = 'meses_venda_reposicao')  as meses
), ref as (
  select max(data_referencia) as dia from public.estoque_bling
), b as (
  select * from public.estoque_bling
  where data_referencia = (select dia from ref)
), m as (
  select * from public.estoque_microvix
  where data_referencia = (select max(data_referencia) from public.estoque_microvix)
), v as (
  select codigo, sum(quantidade) as vendas_90d,
         sum(quantidade) filter (where data_emissao >= (select dia from ref) - 29) as vendas_30d
  from public.vendas_itens
  where data_emissao >= (select dia from ref) - 89 and data_emissao < (select dia from ref) + 1
  group by codigo
)
select b.codigo, b.produto, m.tipo_produto, b.quantidade as saldo_bling, b.data_ultima_venda,
       p.maximo - b.quantidade as necessario,
       coalesce(m.saldo, 0)    as saldo_microvix,
       case when coalesce(m.saldo, 0) >= p.maximo - b.quantidade then p.maximo - b.quantidade else 0 end as transferir,
       case when m.codigo is null then 'Sem saldo no Microvix'
            when m.saldo < p.maximo - b.quantidade then 'Saldo insuficiente no Microvix'
            else 'Repor' end as status,
       b.data_referencia,
       coalesce(v.vendas_90d, 0) as vendas_90d,
       coalesce(v.vendas_30d, 0) as vendas_30d
from b cross join p
left join m on m.codigo = b.codigo
left join v on v.codigo = b.codigo
where b.codigo is not null
  and b.quantidade < p.maximo
  and b.data_ultima_venda >= (b.data_referencia - make_interval(months => p.meses::int))::date;

-- >>> supabase/migrations/20261223000015_campanhas.sql
-- Campanhas por canal (pedido do Gustavo em 23/12/2026): período, produtos, descrição e quanto vendeu.

-- FULL e Amazon FBA são a mesma vitrine do canal de origem, só muda quem envia
alter table public.canais add column canal_principal text references public.canais (nome);
comment on column public.canais.canal_principal is 'Canal de venda ao qual este pertence (ex.: FULL pertence a MERCADO LIVRE - Customic).';
update public.canais set canal_principal = 'MERCADO LIVRE - Customic' where nome = 'FULL';
update public.canais set canal_principal = 'AMAZON' where nome in ('Amazon FBA Classic (Fulfillment)', 'Amazon FBA Onsite');

create table public.campanhas (
  id                  bigint generated always as identity primary key,
  nome                text not null check (btrim(nome) <> ''),
  canal               text not null references public.canais (nome),
  incluir_fulfillment boolean not null default true,
  inicio              date not null,
  fim                 date,
  descricao           text,
  min_pecas           int not null default 1 check (min_pecas >= 1),
  todos_produtos      boolean not null default false,
  criado_por          uuid references public.perfis (id) on delete set null default auth.uid(),
  criado_em           timestamptz not null default now(),
  check (fim >= inicio)
);
comment on column public.campanhas.fim is 'Último dia da campanha, inclusive. Vazio = sem data para acabar.';
comment on column public.campanhas.min_pecas is 'Peças da campanha que o pedido precisa ter para contar. No compre 1 leve 3, use 3.';

create table public.campanha_produtos (
  campanha_id  bigint not null references public.campanhas (id) on delete cascade,
  codigo       text not null,
  produto      text,
  primary key (campanha_id, codigo)
);

alter table public.campanhas enable row level security;
alter table public.campanha_produtos enable row level security;
do $$
declare t text;
begin
  foreach t in array array['campanhas','campanha_produtos'] loop
    execute format('create policy "ler (usuário ativo)" on public.%I for select to authenticated using (public.meu_papel() is not null)', t);
    execute format('create policy "editor/admin escrevem" on public.%I for all to authenticated using (public.pode_editar()) with check (public.pode_editar())', t);
  end loop;
end $$;
revoke all on public.campanhas, public.campanha_produtos from anon;
grant select, insert, update, delete on public.campanhas, public.campanha_produtos to authenticated;

-- Itens vendidos pela campanha: produto dela, no canal, no período, em pedido com o mínimo de peças
create view public.v_campanha_itens with (security_invoker = true) as
select * from (
  select c.id as campanha_id, c.min_pecas, v.numero, v.serie, v.codigo, v.descricao, v.data_emissao, v.canal,
         v.cliente, v.uf, v.quantidade, v.valor_total, v.total,
         sum(v.quantidade) over (partition by c.id, v.numero, v.serie) as pecas_pedido
  from public.campanhas c
  join public.canais k on k.nome = c.canal or (c.incluir_fulfillment and k.canal_principal = c.canal)
  join public.vendas_itens v on v.canal = k.nome
    and v.data_emissao >= c.inicio and (c.fim is null or v.data_emissao < c.fim + 1)
  where c.todos_produtos
     or exists (select 1 from public.campanha_produtos p where p.campanha_id = c.id and p.codigo = v.codigo)
) x
where pecas_pedido >= min_pecas;
revoke all on public.v_campanha_itens from anon;
grant select on public.v_campanha_itens to authenticated;

-- Tela Campanhas: canais para cadastro e campanhas com os resultados
create or replace function public.painel_campanhas() returns jsonb
language sql stable security invoker set search_path = public as $$
select jsonb_build_object(
  'ultima_venda', (select max(data_emissao)::date from vendas_itens),
  -- Canais em uso: com venda nos últimos 6 meses, ou novos, ainda sem venda
  'canais', (select coalesce(jsonb_agg(jsonb_build_object('nome', k.nome,
        'fulfillment', (select coalesce(jsonb_agg(f.nome order by f.ordem), '[]') from canais f where f.canal_principal = k.nome and f.ativo))
      order by k.ordem, k.nome), '[]')
    from canais k where k.ativo and k.canal_principal is null
      and (exists (select 1 from vendas_itens v where v.canal = k.nome and v.data_emissao >= current_date - interval '6 months')
        or not exists (select 1 from vendas_itens v where v.canal = k.nome))),
  'campanhas', (select coalesce(jsonb_agg(x order by x.inicio desc, x.id desc), '[]') from (
    select c.id, c.nome, c.canal, c.incluir_fulfillment, c.inicio, c.fim, c.descricao, c.min_pecas, c.todos_produtos,
           (select count(*) from campanha_produtos p where p.campanha_id = c.id) as produtos,
           coalesce(r.faturamento, 0) as faturamento, coalesce(r.pedidos, 0) as pedidos,
           coalesce(r.unidades, 0) as unidades, coalesce(r.gratis, 0) as gratis
    from campanhas c left join (
      select campanha_id, sum(total) faturamento, count(distinct (numero, serie)) pedidos, sum(quantidade) unidades,
             -- No leve mais, pague menos, a peça grátis sai na nota por R$ 0,00 ou R$ 0,01
             sum(quantidade) filter (where valor_total <= 0.01 * quantidade) gratis
      from v_campanha_itens group by 1) r on r.campanha_id = c.id) x))
$$;

create or replace function public.campanha_detalhe(p_id bigint) returns jsonb
language sql stable security invoker set search_path = public as $$
with i as (select * from v_campanha_itens where campanha_id = p_id),
vendido as (select codigo, max(descricao) descricao, sum(quantidade) unidades, sum(total) faturamento from i group by 1),
cadastrado as (select codigo, produto from campanha_produtos where campanha_id = p_id)
select jsonb_build_object(
  'produtos', (select coalesce(jsonb_agg(x order by x.faturamento desc, x.unidades desc, x.produto), '[]') from (
      select codigo, coalesce(c.produto, v.descricao) produto, coalesce(v.unidades, 0) unidades, coalesce(v.faturamento, 0) faturamento
      from cadastrado c full join vendido v using (codigo)) x),
  'pedidos', (select coalesce(jsonb_agg(x order by x.data desc, x.numero desc), '[]') from (
      select numero, serie, min(data_emissao)::date as data, min(canal) canal, min(cliente) cliente, min(uf) uf,
             sum(quantidade) unidades, sum(total) valor
      from i group by numero, serie order by min(data_emissao) desc limit 1000) x))
$$;

-- Busca de produtos por palavras, em qualquer ordem, no estoque Bling e no que vendeu no último ano.
-- "16" acha "iPhone 16 Pro", mas não "307016" nem "S216".
create or replace function public.texto_busca(t text) returns text
language sql immutable set search_path = public as $$
  select ' ' || btrim(regexp_replace(translate(lower(coalesce(t, '')), 'áàâãäéèêëíìîïóòôõöúùûüç', 'aaaaaeeeeiiiiooooouuuuc'), '[^a-z0-9]+', ' ', 'g'))
$$;
create or replace function public.buscar_produtos_campanha(p_busca text, p_limite int default 1000) returns jsonb
language sql stable security invoker set search_path = public as $$
with catalogo as (
  select distinct on (codigo) codigo, produto from (
    select codigo, produto, 1 fonte from estoque_bling
    where data_referencia = (select max(data_referencia) from estoque_bling) and codigo <> ''
    union all
    select codigo, max(descricao), 2 from vendas_itens
    where data_emissao >= current_date - interval '12 months' group by codigo) t
  order by codigo, fonte
), achados as (
  select codigo, produto from catalogo, lateral (select texto_busca(codigo || ' ' || coalesce(produto, '')) alvo) a
  where btrim(texto_busca(p_busca)) <> ''
    and not exists (select 1 from unnest(string_to_array(btrim(texto_busca(p_busca)), ' ')) w where strpos(alvo, ' ' || w) = 0)
)
select jsonb_build_object('total', (select count(*) from achados),
  'itens', (select coalesce(jsonb_agg(x order by x.produto, x.codigo), '[]') from (select * from achados order by produto, codigo limit p_limite) x))
$$;

-- Grava a campanha e a lista de produtos de uma vez. p_produtos: [{"codigo": "...", "produto": "..."}]
create or replace function public.salvar_campanha(
  p_id bigint, p_nome text, p_canal text, p_incluir_fulfillment boolean, p_inicio date, p_fim date,
  p_descricao text, p_min_pecas int, p_todos_produtos boolean, p_produtos jsonb default '[]'
) returns bigint language plpgsql security invoker set search_path = public as $$
declare v_id bigint := p_id;
begin
  if not public.pode_editar() then raise exception 'Sem permissão para alterar campanhas'; end if;
  if btrim(coalesce(p_nome, '')) = '' then raise exception 'Dê um nome para a campanha'; end if;
  if p_inicio is null then raise exception 'Informe o início da campanha'; end if;
  if p_fim < p_inicio then raise exception 'O término não pode ser antes do início'; end if;
  if not p_todos_produtos and jsonb_array_length(coalesce(p_produtos, '[]')) = 0 then
    raise exception 'Escolha ao menos um produto ou marque todos os produtos do canal';
  end if;

  if v_id is null then
    insert into campanhas (nome, canal, incluir_fulfillment, inicio, fim, descricao, min_pecas, todos_produtos)
    values (btrim(p_nome), p_canal, p_incluir_fulfillment, p_inicio, p_fim, nullif(btrim(p_descricao), ''), p_min_pecas, p_todos_produtos)
    returning id into v_id;
  else
    update campanhas set nome = btrim(p_nome), canal = p_canal, incluir_fulfillment = p_incluir_fulfillment,
      inicio = p_inicio, fim = p_fim, descricao = nullif(btrim(p_descricao), ''), min_pecas = p_min_pecas,
      todos_produtos = p_todos_produtos
    where id = v_id;
    if not found then raise exception 'Essa campanha não existe mais'; end if;
    delete from campanha_produtos where campanha_id = v_id;
  end if;

  if not p_todos_produtos then
    insert into campanha_produtos (campanha_id, codigo, produto)
    select distinct on (r ->> 'codigo') v_id, r ->> 'codigo', r ->> 'produto' from jsonb_array_elements(p_produtos) r;
  end if;
  return v_id;
end $$;

revoke execute on function public.painel_campanhas(), public.campanha_detalhe(bigint), public.texto_busca(text),
  public.buscar_produtos_campanha(text, int),
  public.salvar_campanha(bigint, text, text, boolean, date, date, text, int, boolean, jsonb) from public, anon;
grant execute on function public.painel_campanhas(), public.campanha_detalhe(bigint), public.texto_busca(text),
  public.buscar_produtos_campanha(text, int),
  public.salvar_campanha(bigint, text, text, boolean, date, date, text, int, boolean, jsonb) to authenticated;

-- >>> supabase/migrations/20261223000016_busca_produtos.sql
-- Busca de produtos vendidos por SKU ou descrição, para a tela Preços (pedido do Gustavo em 23/12/2026).
-- Todas as palavras digitadas precisam aparecer; o SKU exato vem primeiro, depois os que mais venderam.
create or replace function public.buscar_produtos(p_termo text, p_limite int default 12)
returns table (codigo text, descricao text, unidades numeric, ultima_venda date)
language sql stable security invoker set search_path = public as $$
  with termos as (
    select '%' || replace(replace(replace(t, '\', '\\'), '%', '\%'), '_', '\_') || '%' as padrao
    from regexp_split_to_table(btrim(p_termo), '\s+') t
  )
  select v.codigo, (array_agg(v.descricao order by v.data_emissao desc))[1],
         sum(v.quantidade), max(v.data_emissao)::date
  from vendas_itens v
  where v.codigo <> '' and btrim(p_termo) <> ''
    and not exists (select 1 from termos where (v.codigo || ' ' || coalesce(v.descricao, '')) not ilike padrao)
  group by v.codigo
  order by (v.codigo = btrim(p_termo)) desc, sum(v.quantidade) desc, v.codigo
  limit least(greatest(p_limite, 1), 50)
$$;

revoke execute on function public.buscar_produtos(text, int) from public, anon;
grant execute on function public.buscar_produtos(text, int) to authenticated;
