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

-- >>> supabase/migrations/20261224000017_produtos_excesso.sql
-- Produtos em excesso (pedido do Gustavo em 24/12/2026): lista editável por onda e quanto vendeu por período.
create table public.ondas_excesso (
  id     int primary key,
  nome   text not null,
  faixa  text not null
);
insert into public.ondas_excesso values
  (1, '1ª onda', 'Acima de R$ 15 mil de excesso'),
  (2, '2ª onda', 'De R$ 7,5 mil a R$ 15 mil de excesso'),
  (3, '3ª onda', 'De R$ 5 mil a R$ 7,5 mil de excesso'),
  (4, 'Demais', 'Abaixo de R$ 5 mil de excesso');

create table public.produtos_excesso (
  codigo        text primary key check (codigo <> ''),
  produto       text,
  onda          int not null references public.ondas_excesso (id),
  incluido_em   timestamptz not null default now(),
  retirado_em   timestamptz
);
comment on column public.produtos_excesso.retirado_em is 'Preenchido = fora da lista e dos totais, mas pode voltar.';

alter table public.ondas_excesso enable row level security;
alter table public.produtos_excesso enable row level security;
create policy "ler (usuário ativo)" on public.ondas_excesso for select to authenticated using (public.meu_papel() is not null);
create policy "ler (usuário ativo)" on public.produtos_excesso for select to authenticated using (public.meu_papel() is not null);
create policy "editor/admin escrevem" on public.produtos_excesso for all to authenticated using (public.pode_editar()) with check (public.pode_editar());
revoke all on public.ondas_excesso, public.produtos_excesso from anon;
grant select on public.ondas_excesso, public.produtos_excesso to authenticated;
grant insert, update, delete on public.produtos_excesso to authenticated;

-- Tela Excesso: a lista com as vendas do período (todos os canais, pela data da nota) e o vendido por dia e onda.
-- ultima_venda é a mais recente de todo o histórico, não só do período.
create or replace function public.painel_excesso(p_inicio date, p_fim date) returns jsonb
language sql stable security invoker set search_path = public as $$
with v as (
  select p.codigo, p.onda, p.retirado_em, v.data_emissao::date dia, v.quantidade, v.total
  from produtos_excesso p join vendas_itens v on v.codigo = p.codigo
  where v.data_emissao >= p_inicio and v.data_emissao < p_fim + 1
), mvx as (
  select codigo, saldo from estoque_microvix where data_referencia = (select max(data_referencia) from estoque_microvix)
)
select jsonb_build_object(
  'ultima_venda', (select max(data_emissao)::date from vendas_itens),
  'data_estoque', (select max(data_referencia) from estoque_microvix),
  'ondas', (select jsonb_agg(o order by o.id) from ondas_excesso o),
  'produtos', (select coalesce(jsonb_agg(x order by x.faturamento desc, x.codigo), '[]') from (
      select p.codigo, p.produto, p.onda, p.retirado_em, coalesce(m.saldo, 0) estoque,
             coalesce(s.unidades, 0) unidades, coalesce(s.faturamento, 0) faturamento,
             (select max(data_emissao)::date from vendas_itens u where u.codigo = p.codigo) ultima_venda
      from produtos_excesso p
      left join mvx m on m.codigo = p.codigo
      left join (select codigo, sum(quantidade) unidades, sum(total) faturamento from v group by 1) s on s.codigo = p.codigo) x),
  'por_dia', (select coalesce(jsonb_agg(x order by x.dia), '[]') from (
      select dia, onda, sum(quantidade) unidades, sum(total) faturamento from v where retirado_em is null group by 1, 2) x))
$$;

-- Busca para incluir na lista: Microvix (onde fica o excesso, mesmo sem venda), Bling e vendas do último ano.
-- Mostra só o que ainda não está na lista; o que foi retirado volta a aparecer aqui.
create or replace function public.buscar_produtos_excesso(p_busca text, p_limite int default 1000) returns jsonb
language sql stable security invoker set search_path = public as $$
with catalogo as (
  select distinct on (codigo) codigo, produto from (
    select codigo, nome produto, 1 fonte from estoque_microvix
    where data_referencia = (select max(data_referencia) from estoque_microvix)
    union all
    select codigo, produto, 2 from estoque_bling
    where data_referencia = (select max(data_referencia) from estoque_bling) and codigo <> ''
    union all
    select codigo, max(descricao), 3 from vendas_itens
    where data_emissao >= current_date - interval '12 months' and codigo <> '' group by codigo
    union all
    select codigo, produto, 4 from produtos_excesso where retirado_em is not null) t
  order by codigo, fonte
), achados as (
  select codigo, produto from catalogo c, lateral (select texto_busca(codigo || ' ' || coalesce(produto, '')) alvo) a
  where btrim(texto_busca(p_busca)) <> ''
    and not exists (select 1 from produtos_excesso p where p.codigo = c.codigo and p.retirado_em is null)
    and not exists (select 1 from unnest(string_to_array(btrim(texto_busca(p_busca)), ' ')) w where strpos(alvo, ' ' || w) = 0)
)
select jsonb_build_object('total', (select count(*) from achados),
  'itens', (select coalesce(jsonb_agg(x order by x.produto, x.codigo), '[]') from (select * from achados order by produto, codigo limit p_limite) x))
$$;

revoke execute on function public.painel_excesso(date, date), public.buscar_produtos_excesso(text, int) from public, anon;
grant execute on function public.painel_excesso(date, date), public.buscar_produtos_excesso(text, int) to authenticated;

-- >>> supabase/migrations/20261224000018_lista_inicial_excesso.sql
-- Lista inicial: aba "Produtos em Excesso2" da planilha do setor (1.011 produtos).
insert into public.produtos_excesso (codigo, onda)
select codigo, onda from (values
  (1, '299133 299134 299909 299911 301969 302040 302766 305383 306394 306476 306477 306541 306542 306544 306557 306561 306565 306569 306573 307545 308238 308239 308240 308241 308242 308387 308388'),
  (2, '298178 299523 299555 299556 299902 299903 299906 299907 300325 300643 301024 301048 301050 301281 301289 301805 302039 302410 302416 302417 302419 302767 302998 303561 303565 303567 305379 305380 305399 305416 305456 305471 305519 305521 305990 306459 306460 306462 306463 306464 306466 306471 306475 306481 306484 306485 306487 306488 306489 306490 306491 306515 306517 306543 306545 306546 306548 306549 306553 306554 306555 306558 306560 306562 306564 306566 306568 306570 306571 306574 306575 306576 306577 306578 306579 306582 306583 306586 306587 306591 306594 306611 306631 306635 306639 306643 307204 307205 307206 307560 307611 307613 307617 307888 307890 307962 308032 308033 308034 308041 308043 308111 308112 308197'),
  (3, '297380 298638 299111 299135 299325 299525 299527 299883 300138 300297 300588 300687 301339 302764 302765 303312 304613 304614 304615 305396 305397 305454 305468 305482 305484 305485 305487 305506 305507 305508 305509 305511 305520 305522 305523 305534 305535 305536 305538 305730 305768 305807 305864 305884 305916 305917 305984 306139 306199 306200 306201 306472 306473 306474 306478 306479 306480 306482 306483 306486 306492 306498 306502 306503 306505 306506 306507 306508 306509 306511 306512 306513 306516 306518 306519 306520 306521 306522 306523 306524 306525 306536 306538 306540 306547 306551 306556 306559 306563 306567 306572 306581 306585 306589 306590 306595 306597 306598 306599 306601 306602 306603 306607 306610 306615 306619 306633 306634 306641 306883 306884 307049 307051 307055 307057 307062 307069 307070 307077 307086 307089 307090 307093 307094 307097 307098 307174 307190 307191 307240 307246 307247 307250 307341 307360 307375 307380 307413 307446 307448 307449 307451 307452 307555 307599 307601 307605 307606 307608 307612 307614 307615 307616 307618 307631 307891 307938 307961 307963 308527 308528 308529 308571 308795 308796 308797'),
  (4, '16376 23572 23573 263031 264372 267024 267381 267384 270149 272691 274207 274210 274211 274212 274213 275218 275398 275399 275470 275471 280443 280445 281398 281399 281958 283498 283638 284904 284905 284906 284907 285371 285373 285374 285375 285377 285811 285812 285816 286890 286895 287564 287565 288226 288703 288710 288979 288980 288987 288988 288990 288997 289067 289766 289769 289770 289771 289772 289773 289774 289776 291744 291745 291746 292941 293089 293348 294020 294037 294066 294083 294363 295209 295210 295211 295212 295250 295251 295252 295474 296088 296091 296092 296093 296119 296344 296347 296366 296443 296444 296445 296446 296447 296448 296449 296450 296451 296452 296453 296454 296456 296458 296459 296460 296463 296585 296586 296587 296588 296591 296592 296593 296597 296618 296619 296857 297346 297374 297375 297379 297397 297525 297714 297715 297716 297717 297742 297743 297758 297759 297760 297761 297950 297951 297970 297985 297986 298176 298179 298225 298345 298346 298347 298573 298574 298621 298634 298635 298714 298724 298797 298798 298799 298871 298881 298882 298883 298884 298885 298913 298914 298915 298916 298918 298920 298921 298922 298923 298924 298925 298926 298927 298928 298929 299112 299130 299136 299137 299138 299141 299142 299144 299145 299312 299313 299314 299315 299316 299317 299406 299407 299512 299522 299524 299528 299550 299551 299553 299554 299618 299619 299623 299768 299770 299771 299773 299774 299775 299776 299779 299780 299781 299783 299785 299786 299791 299792 299793 299794 299795 299796 299797 299798 299799 299800 299801 299804 299805 299808 299809 299810 299811 299822 299828 299830 299831 299882 299889 299897 299898 299899 299905 299973 299975 299983 299989 299990 300020 300022 300143 300144 300271 300273 300276 300277 300309 300310 300311 300312 300313 300356 300372 300381 300382 300383 300384 300385 300386 300387 300551 300562 300563 300564 300581 300583 300589 300591 300592 300593 300594 300601 300633 300634 300635 300638 300639 300640 300641 300642 300678 300679 300681 300683 300688 300689 300842 300843 300892 301002 301003 301004 301045 301046 301047 301049 301066 301067 301068 301069 301071 301072 301073 301074 301075 301156 301157 301159 301166 301199 301200 301220 301224 301226 301230 301234 301236 301237 301238 301240 301241 301271 301272 301273 301274 301275 301276 301277 301279 301282 301319 301324 301325 301331 301333 301396 301397 301398 301592 301593 301594 301595 301596 301598 301733 301806 301812 301863 301895 301971 301973 301974 301975 301976 301977 302026 302028 302030 302031 302032 302033 302034 302035 302036 302037 302038 302057 302194 302195 302197 302198 302199 302202 302203 302204 302321 302322 302323 302325 302326 302327 302362 302363 302374 302375 302377 302378 302396 302397 302400 302401 302402 302405 302407 302408 302409 302411 302414 302415 302516 302587 302588 302589 302591 302592 302631 302632 302643 302644 302645 302647 302648 302649 302650 302668 302669 302670 302671 302672 302674 302768 302779 303016 303017 303018 303020 303021 303022 303023 303025 303026 303027 303028 303029 303051 303052 303053 303054 303055 303056 303058 303083 303084 303085 303086 303087 303088 303089 303091 303092 303093 303094 303095 303096 303099 303100 303236 303237 303316 303317 303318 303319 303333 303336 303337 303338 303339 303340 303341 303342 303343 303366 303377 303378 303560 303564 303566 303718 303791 303793 303796 303798 303799 303803 303804 303805 303876 303877 303878 303879 303954 303955 303956 303957 303960 303961 303962 303963 303964 303965 303966 303967 303968 303969 303970 303971 303972 303973 303974 303975 303976 303977 303978 303979 303980 304096 304097 304359 304360 304361 304362 304363 304365 304366 304367 304368 304369 304370 304371 304372 304373 304374 304375 304376 304377 304378 304379 304441 304442 304443 304480 304481 304498 304541 304588 304590 304591 304592 304593 304611 304612 304652 304808 304809 304810 304811 304812 304814 304909 304911 304912 305024 305025 305026 305100 305101 305102 305103 305104 305105 305110 305113 305114 305115 305116 305117 305196 305274 305275 305276 305277 305620 305621 305622 305623 305624 305625 305626 305627 305670 305671 305672 305673 305691 305692 305693 305694 305695 305696 305697 305698 305699 305701 305710 305711 305720 305776 305777 305778 305779 305780 305781 305855 306031 306033 306034 306035 306036 306074 306075 306076 306082 306083 306084 306085 306091 306113 306677 306678 306679 306680 306681 306683 306957 307033 307118 307119 307120 307121 307122 307123 307124 307125 307126 307127 307128 307129 307130 307131 307132 307135 307136 307137 307138 307139 307286 307384 307385 307386 307387 307388 307389 307427 307428 307429 307430 307587 307588 307589 307677 307692 307710 307732 307778 307779 307782 307836 308202 308204 308308 308309 308310 308311 308312 308313 308314 308315 308316 308317 308318 308319 308393 308394 308395 308396 308397 308530 308648 308674 308695 308785 308793 308794 308843 308844')
) l (onda, codigos), unnest(string_to_array(codigos, ' ')) codigo;

-- Nome que já está no sistema
update public.produtos_excesso p set produto = coalesce(
  (select nome from public.estoque_microvix m where m.codigo = p.codigo order by data_referencia desc limit 1),
  (select e.produto from public.estoque_bling e where e.codigo = p.codigo order by data_referencia desc limit 1),
  (select descricao from public.vendas_itens v where v.codigo = p.codigo order by data_emissao desc limit 1))
where p.produto is null;

-- Os que o sistema não conhecia usam o nome da planilha
update public.produtos_excesso p set produto = split_part(l, '|', 2)
from regexp_split_to_table($nomes$
16376|PELÍCULA ELFO APPLE IPHONE 4/4S VIDRO
264372|PELÍCULA ELFO SAMSUNG GALAXY J5 VIDRO
267024|PELÍCULA ELFO LG K10 VIDRO
267381|PELÍCULA ELFO SAMSUNG J1 2016 VIDRO
274207|PELÍCULA ELFO SAMSUNG GALAXY J1 VIDRO
280443|PELÍCULA ELFO LG G6 VIDRO
280445|PELÍCULA ELFO MOTOROLA MOTO E4 PLUS VIDRO
283638|PELÍCULA ELFO SAMSUNG J7 PRO VIDRO
285371|PELÍCULA ELFO SAMSUNG J5 PRO GEL PREMIUM 7 CAMADAS
294066|PELÍCULA ELFO APPLE IPHONE XR VERSO GEL PREMIUM 7 CAMADAS
296093|PELÍCULA CUSTOMIC SAMSUNG GALAXY A30 VIDRO 3D
296459|PELÍCULA CUSTOMIC MOTOROLA MOTO G7 POWER VIDRO 3D
298724|PELÍCULA CUSTOMIC APPLE IPHONE 11 PRO VIDRO 3D VB
298881|PELÍCULA CUSTOMIC MOTOROLA MOTO E6 PLUS VIDRO 3D PRETA
299550|PELÍCULA CUSTOMIC MOTOROLA MOTO ONE MACRO VIDRO 3D PRETA
299551|PELÍCULA CUSTOMIC SAMSUNG GALAXY A20S VIDRO 3D PRETA
299623|PELÍCULA CUSTOMIC SAMSUNG GALAXY S20 ULTRA BLINDADA EXTREME
299801|PELÍCULA CUSTOMIC SAMSUNG GALAXY A31 VIDRO 3D QSQ
299808|PELÍCULA CUSTOMIC SAMSUNG MOTO ONE FUSION VIDRO 3D QSQ
299905|PELÍCULA CUSTOMIC APPLE IPHONE 12 PRO MAX VIDRO 3D
300372|PELÍCULA APPLE IPHONE 12/12 PRO BORDA CURVA IPLACECORP EASY APLICATOR
300601|PELÍCULA CUSTOMIC APPLE IPHONE 11 PRO VIDRO 3D ANTIBLUE EASY INSTALATION
301166|PELÍCULA CUSTOMIC SAMSUNG GALAXY A11 VIDRO 3D QSQ
301220|PELÍCULA IPLACE APPLE IPHONE 12 PRO MAX ANTI BACTERIA
301240|PELÍCULA CUSTOMIC SAMSUNG GALAXY A32 5G VIDRO 3D QSQ
301975|PELÍCULA CUSTOMIC MOTOROLA MOTO EDGE 20/20 PRO GEL 3D SUPREME
301976|PELÍCULA CUSTOMIC MOTOROLA MOTO EDGE 20 LITE/20 FUSION GEL 3D SUPREME
302026|PELÍCULA IPLACE APPLE IPHONE 13 MINI ANTI BLUE
302028|PELÍCULA IPLACE APPLE IPHONE 13 PRO MAX ANTI BLUE
302031|PELÍCULA IPLACE APPLE IPHONE 13 PRO MAX ANTIBACTERIA
302032|PELÍCULA IPLACE APPLE IPHONE 13 MINI ESPELHO
302034|PELÍCULA IPLACE APPLE IPHONE 13 PRO MAX ESPELHO
302035|PELÍCULA IPLACE APPLE IPHONE 13 MINI GAMER
302036|PELÍCULA IPLACE APPLE IPHONE 13 / 13 PRO GAMER
302037|PELÍCULA IPLACE APPLE IPHONE 13 PRO MAX GAMER
302195|PELÍCULA ELFO SAMSUNG GALAXY M62 VIDRO 3D
302197|PELÍCULA ELFO SAMSUNG GALAXY M12 VIDRO 3D
302199|PELÍCULA ELFO SAMSUNG GALAXY A22 4G VIDRO
302202|PELÍCULA ELFO SAMSUNG GALAXY A03S VIDRO 3D
302203|PELÍCULA ELFO MOTOROLA MOTO G60 VIDRO
302375|PELÍCULA ELFO MOTOROLA MOTO G50 5G VIDRO 3D
302587|PELÍCULA CUSTOMIC APPLE IPHONE 11 SKIN VERSO
302588|PELÍCULA CUSTOMIC APPLE IPHONE 12/12 PRO SKIN VERSO
302589|PELÍCULA CUSTOMIC APPLE IPHONE 12 PRO MAX SKIN VERSO
302591|PELÍCULA CUSTOMIC APPLE IPHONE 13 PRO SKIN VERSO
302592|PELÍCULA CUSTOMIC APPLE IPHONE 13 PRO MAX SKIN VERSO
302631|PELÍCULA CUSTOMIC MOTOROLA G200 5G/EDGE S30 GEL PREMIUM 7 CAMADAS
302643|PELÍCULA CUSTOMIC SAMSUNG GALAXY S8/S9 BLINDADA 9D
302644|PELÍCULA CUSTOMIC SAMSUNG GALAXY S8 PLUS/S9 PLUS BLINDADA 9D
302645|PELÍCULA CUSTOMIC SAMSUNG GALAXY S10 BLINDADA 9D
302647|PELÍCULA CUSTOMIC SAMSUNG GALAXY S20 BLINDADA 9D
302650|PELÍCULA CUSTOMIC SAMSUNG GALAXY NOTE 20 ULTRA BLINDADA 9D
302668|PELÍCULA CUSTOMIC MOTOROLA MOTO G POWER 2022 GEL PREMIUM 7 CAMADAS
302669|PELÍCULA CUSTOMIC MOTOROLA GALAXY M22 GEL PREMIUM 7 CAMADAS
302670|PELÍCULA CUSTOMIC APPLE IPHONE 11/XR GEL PRIVACIDADE
302671|PELÍCULA CUSTOMIC APPLE IPHONE 12/12 PRO GEL PRIVACIDADE
302674|PELÍCULA CUSTOMIC APPLE IPHONE 13 PRO MAX/14 PLUS GEL PRIVACIDADE
303020|PELÍCULA ELFO MOTOROLA MOTO G31/G41 VIDRO 3D .
303022|PELÍCULA ELFO MOTOROLA MOTO G71 VIDRO 3D .
303023|PELÍCULA ELFO MOTOROLA MOTO G200 VIDRO .
303025|PELÍCULA ELFO MOTOROLA MOTO E20 VIDRO .
303027|PELÍCULA ELFO MOTOROLA MOTO G10 VIDRO .
303052|PELÍCULA CUSTOMIC SAMSUNG GALAXY S21 FE 5G GEL 3D SUPREME
303084|PELÍCULA ELFO SAMSUNG GALAXY A13 VIDRO
303085|PELÍCULA ELFO SAMSUNG GALAXY A33 VIDRO
303086|PELÍCULA ELFO SAMSUNG GALAXY A03 VIDRO
303087|PELÍCULA ELFO SAMSUNG GALAXY A53 VIDRO
303096|PELÍCULA CUSTOMIC APPLE WATCH 45 MM CERÂMICA 3D
303236|PELÍCULA ELFO APPLE IPHONE 13 MINI VIDRO
303333|PELÍCULA CUSTOMIC MOTOROLA MOTO G52/EDGE 30 GEL 3D SUPREME
303337|PELÍCULA CUSTOMIC SAMSUNG GALAXY A73 5G GEL 3D SUPREME
303338|PELÍCULA CUSTOMIC SAMSUNG GALAXY M13/M23/M33/F23 GEL 3D SUPREME
303339|PELÍCULA CUSTOMIC SAMSUNG GALAXY M53 GEL 3D SUPREME
303340|PELÍCULA CUSTOMIC MOTOROLA MOTO G52 GEL PREMIUM 7 CAMADAS
303341|PELÍCULA CUSTOMIC SAMSUNG GALAXY A23 4G/A42 5G/F02S/F12 GEL PREMIUM 7 CAMADAS
303342|PELÍCULA ELFO SAMSUNG GALAXY A73 5G VIDRO
303343|PELÍCULA ELFO SAMSUNG GALAXY A73 5G VIDRO 3D
303366|PELÍCULA CUSTOMIC APPLE IPHONE 12/12 PRO ANTI BLUE EASY INSTALATION
303377|PELÍCULA ELFO MOTOROLA MOTO G52 VIDRO
303793|PELÍCULA IPLACE APPLE IPHONE 14 PRO ANTIBACTERIA
303796|PELÍCULA IPLACE APPLE IPHONE 14 PLUS ANTI BLUE
303798|PELÍCULA IPLACE APPLE IPHONE 14 PRO MAX ANTI BLUE
303799|PELÍCULA IPLACE APPLE IPHONE 14 GAMER
303803|PELÍCULA IPLACE APPLE IPHONE 14 PRIVACIDADE
303804|PELÍCULA IPLACE APPLE IPHONE 14 PLUS PRIVACIDADE
303805|PELÍCULA IPLACE APPLE IPHONE 14 PRO PRIVACIDADE
303955|PELÍCULA CUSTOMIC APPLE WATCH 2 40MM VIDRO CASE
303957|PELÍCULA CUSTOMIC APPLE WATCH 2 42MM VIDRO CASE
303962|PELÍCULA CUSTOMIC APPLE IPHONE 11/12 VIDRO FRAME ROXO
303963|PELÍCULA CUSTOMIC APPLE IPHONE 11/12 VIDRO FRAME OURO
303967|PELÍCULA CUSTOMIC APPLE IPHONE 12 PRO VIDRO FRAME OURO
303976|PELÍCULA CUSTOMIC APPLE IPHONE 13 PRO/13 PRO MAX VIDRO FRAME OURO
304359|PELÍCULA CUSTOMIC APPLE IPHONE 14/14 PLUS VIDRO FRAME PRETO
304361|PELÍCULA CUSTOMIC APPLE IPHONE 14/14 PLUS VIDRO FRAME PRATA
304362|PELÍCULA CUSTOMIC APPLE IPHONE 14/14 PLUS VIDRO FRAME GRAFITE
304363|PELÍCULA CUSTOMIC APPLE IPHONE 14/14 PLUS VIDRO FRAME ROSE
304365|PELÍCULA CUSTOMIC APPLE IPHONE 14/14 PLUS VIDRO FRAME ROXO
304368|PELÍCULA CUSTOMIC APPLE IPHONE 14/14 PLUS VIDRO FRAME AZUL ESCURO
304369|PELÍCULA CUSTOMIC APPLE IPHONE 14 PRO/14 PRO MAX VIDRO FRAME PRETO
304370|PELÍCULA CUSTOMIC APPLE IPHONE 14 PRO/14 PRO MAX VIDRO FRAME OURO
304377|PELÍCULA CUSTOMIC APPLE GALAXY S22 ULTRA 5G VIDRO FRAME PRETO
304378|PELÍCULA CUSTOMIC APPLE GALAXY S22 ULTRA 5G VIDRO FRAME PRATA
304379|PELÍCULA CUSTOMIC APPLE GALAXY S22 ULTRA 5G VIDRO FRAME GRAFITE
304441|PELÍCULA ELFO APPLE IPHONE 14 PRO VIDRO
304443|PELÍCULA CUSTOMIC SAMSUNG GALAXY S22+ CERÂMICA 3D
304498|PELÍCULA IPLACE APPLE IPHONE 13/13 PRO PRIVACIDADE
304588|PELÍCULA CUSTOMIC APPLE IPHONE 14 PRO ANTIBACTERIA EASY INSTALATION
304812|PELÍCULA ELFO SAMSUNG MOTO E22 VIDRO 3D 0
304814|PELÍCULA CUSTOMIC SAMSUNG GALAXY S23 PLUS BLINDADA 9D 0
304909|PELÍCULA CUSTOMIC APPLE IPHONE 14 PRO GEL PRIVACIDADE .
304911|PELÍCULA CUSTOMIC SAMSUNG GALAXY S22 5G GEL PRIVACIDADE .
304912|PELÍCULA CUSTOMIC APPLE GALAXY S22 PLUS 5G GEL PRIVACIDADE .
305101|PELÍCULA CUSTOMIC MOTOROLA MOTO G13/G23/G53 GEL 3D SUPREME 0
305102|PELÍCULA CUSTOMIC SAMSUNG GALAXY A14 5G/F14/M14 GEL 3D SUPREME 0
305104|PELÍCULA CUSTOMIC SAMSUNG GALAXY M54 GEL 3D SUPREME 0
305105|PELÍCULA CUSTOMIC SAMSUNG GALAXY A24/A34 GEL 3D SUPREME
305110|PELÍCULA ELFO SAMSUNG GALAXY M54 VIDRO 3D 0
305115|PELÍCULA ELFO MOTOROLA MOTO G53 VIDRO 3D
305196|PELÍCULA ELFO SAMSUNG GALAXY A54 VIDRO
305620|PELÍCULA CUSTOMIC APPLE IPHONE 15 GEL 3D SUPREME .
305626|PELÍCULA CUSTOMIC SAMSUNG GALAXY S23 ULTRA VIDRO FRAME PRETO
305691|PELÍCULA CUSTOMIC APPLE IPHONE 15/15 PLUS VIDRO FRAME PRETO
305694|PELÍCULA CUSTOMIC APPLE IPHONE 15/15 PLUS VIDRO FRAME ROSA
305695|PELÍCULA CUSTOMIC APPLE IPHONE 15/15 PLUS VIDRO FRAME AZUL CLARO
305698|PELÍCULA CUSTOMIC APPLE IPHONE 15 PRO/15 PRO MAX VIDRO FRAME PRATA
305699|PELÍCULA CUSTOMIC APPLE IPHONE 15 PRO/15 PRO MAX VIDRO FRAME GRAFITE
305701|PELÍCULA CUSTOMIC APPLE IPHONE 15 PRO/15 PRO MAX VIDRO FRAME TITANIUM
305711|PELÍCULA MOTOROLA MOTO G84 VIDRO 3D .
305779|PELÍCULA CUSTOMIC APPLE IPHONE 15 PRO GEL PRIVACIDADE .
305780|PELÍCULA CUSTOMIC APPLE IPHONE 15 PRO MAX GEL PRIVACIDADE .
306033|PELÍCULA CUSTOMIC APPLE IPHONE 13/13 MINI VIDRO FRAME PRATA
306034|PELÍCULA CUSTOMIC APPLE IPHONE 13/13 MINI VIDRO FRAME OURO
306035|PELÍCULA CUSTOMIC APPLE IPHONE 13/13 MINI VIDRO FRAME AZUL ESCURO
306076|PELÍCULA CUSTOMIC SAMSUNG GALAXY S24 ULTRA GEL 3D SUPREME .
306083|PELÍCULA ELFO SAMSUNG GALAXY A15 5G VIDRO 3D .
306679|PELÍCULA CUSTOMIC SAMSUNG GALAXY S24 ULTRA VIDRO FRAME PRETO
307119|PELÍCULA CUSTOMIC APPLE IPHONE 16/16 PLUS VIDRO FRAME PRATA
307123|PELÍCULA CUSTOMIC APPLE IPHONE 16 PRO/16 PRO MAX VIDRO FRAME MARROM
307125|PELÍCULA CUSTOMIC APPLE IPHONE 16 PRO/16 PRO MAX VIDRO FRAME PRETO
307126|PELÍCULA CUSTOMIC APPLE IPHONE 16 PRO/16 PRO MAX VIDRO FRAME TITANIUM
307129|PELÍCULA CUSTOMIC APPLE IPHONE 16 PRO MAX GEL 3D SUPREME .
307132|PELÍCULA CUSTOMIC APPLE IPHONE 16 PRO MAX GEL PRIVACIDADE .
307135|PELÍCULA . SAMSUNG GALAXY A35 5G VIDRO 3D .
307136|PELÍCULA . APPLE IPHONE 16 VIDRO 3D .
307137|PELÍCULA . APPLE IPHONE 16 PRO VIDRO 3D .
307139|PELÍCULA . APPLE IPHONE 16 PRO MAX VIDRO 3D .
307587|PELÍCULA CUSTOMIC SAMSUNG GALAXY S25 GEL 3D SUPREME
307588|PELÍCULA CUSTOMIC SAMSUNG GALAXY S25 ULTRA GEL 3D SUPREME
307589|PELÍCULA CUSTOMIC SAMSUNG GALAXY S25+ GEL 3D SUPREME
307692|PELÍCULA . APPLE IPHONE 16E VIDRO 3D .
308311|PELÍCULA CUSTOMIC APPLE IPHONE 17 VIDRO FRAME SLIM PRETO
308314|PELÍCULA CUSTOMIC APPLE IPHONE 17 VIDRO FRAME SLIM ROXO
308316|PELÍCULA CUSTOMIC APPLE IPHONE 17 PRO/ 17 PRO MAX VIDRO FRAME SLIM PRATA
308317|PELÍCULA CUSTOMIC APPLE IPHONE 17 PRO/ 17 PRO MAX VIDRO FRAME SLIM TITANIUN
308318|PELÍCULA CUSTOMIC APPLE IPHONE 17 PRO/ 17 PRO MAX VIDRO FRAME SLIM LARANJA
308319|PELÍCULA CUSTOMIC APPLE IPHONE 17 PRO/ 17 PRO MAX VIDRO FRAME SLIM AZUL
308395|PELÍCULA . APPLE IPHONE 17 PRO VIDRO 3D
308396|PELÍCULA . APPLE IPHONE 17 PRO MAX VIDRO 3D
308674|PELÍCULA TABLET FOSCA HIDROGEL
$nomes$, E'\n') l
where p.codigo = split_part(l, '|', 1) and p.produto is null;

-- >>> supabase/migrations/20261224000019_curva_abc.sql
-- Curva ABC dos produtos (pedido do Gustavo em 24/12/2026) e dias de estoque de cada um.

-- Classe de cada produto vendido no período: A = os que somam 80% das vendas (inclui o que cruza os 80%),
-- B = até 95%, C = o resto. p_criterio: 'faturamento' ou 'unidades'. p_canais nulo = todos os canais.
create or replace function public.classificar_abc(p_inicio date, p_fim date, p_criterio text default 'faturamento', p_canais text[] default null)
returns table (codigo text, produto text, unidades numeric, faturamento numeric, posicao int, participacao numeric, acumulado numeric, classe text)
language sql stable security invoker set search_path = public as $$
with v as (
  select i.codigo, (array_agg(i.descricao order by i.data_emissao desc))[1] produto,
         sum(i.quantidade) unidades, sum(i.total) faturamento,
         case when p_criterio = 'unidades' then sum(i.quantidade) else sum(i.total) end valor
  from vendas_itens i
  where i.data_emissao >= p_inicio and i.data_emissao < p_fim + 1 and i.codigo <> ''
    and (p_canais is null or i.canal = any (p_canais))
  group by i.codigo
), s as (
  select v.*, row_number() over w posicao, sum(valor) over () geral, sum(valor) over w soma
  from v window w as (order by valor desc, v.codigo rows unbounded preceding)
)
select s.codigo, s.produto, s.unidades, s.faturamento, s.posicao::int,
       coalesce(s.valor * 100 / nullif(s.geral, 0), 0), coalesce(s.soma * 100 / nullif(s.geral, 0), 0),
       case when s.valor <= 0 then 'C'
            when s.soma - s.valor < s.geral * 0.80 then 'A'
            when s.soma - s.valor < s.geral * 0.95 then 'B' else 'C' end
from s
$$;

-- Tela Curva ABC: a classificação com o saldo atual e a venda por dia que consome esse saldo.
-- venda_dia é a média dos 90 dias até a data do estoque Bling, sem FULL e Amazon FBA (saem de outro estoque),
-- e não muda com o período nem com o canal escolhidos. saldo_bling nulo = produto fora da planilha do Bling.
create or replace function public.painel_abc(p_inicio date, p_fim date, p_criterio text default 'faturamento', p_canais text[] default null)
returns jsonb language sql stable security invoker set search_path = public as $$
with ref as (
  select (select max(data_referencia) from estoque_bling) bling, (select max(data_referencia) from estoque_microvix) microvix
), b as (
  select codigo, sum(quantidade) saldo from estoque_bling
  where data_referencia = (select bling from ref) and codigo <> '' group by codigo
), m as (
  select codigo, saldo from estoque_microvix where data_referencia = (select microvix from ref)
), g as (
  select i.codigo, sum(i.quantidade) / 90 por_dia
  from vendas_itens i join canais c on c.nome = i.canal
  where c.canal_principal is null
    and i.data_emissao >= (select bling from ref) - 89 and i.data_emissao < (select bling from ref) + 1
  group by i.codigo
)
select jsonb_build_object(
  'ultima_venda', (select max(data_emissao)::date from vendas_itens),
  'data_bling', (select bling from ref),
  'data_microvix', (select microvix from ref),
  'canais', (select coalesce(jsonb_agg(jsonb_build_object('nome', c.nome, 'estoque_proprio', c.canal_principal is null) order by c.ordem), '[]')
    from canais c where exists (select 1 from vendas_itens i where i.canal = c.nome and i.data_emissao >= p_inicio and i.data_emissao < p_fim + 1)),
  'produtos', (select coalesce(jsonb_agg(x order by x.posicao), '[]') from (
      select a.codigo, a.produto, a.unidades, a.faturamento, a.posicao, round(a.participacao, 4) participacao,
             round(a.acumulado, 4) acumulado, a.classe, b.saldo saldo_bling, coalesce(m.saldo, 0) saldo_microvix,
             round(coalesce(g.por_dia, 0), 6) venda_dia
      from classificar_abc(p_inicio, p_fim, p_criterio, p_canais) a
      left join b on b.codigo = a.codigo
      left join m on m.codigo = a.codigo
      left join g on g.codigo = a.codigo) x))
$$;

revoke execute on function public.classificar_abc(date, date, text, text[]), public.painel_abc(date, date, text, text[]) from public, anon;
grant execute on function public.classificar_abc(date, date, text, text[]), public.painel_abc(date, date, text, text[]) to authenticated;

-- >>> supabase/migrations/20261224000020_lista_compra.sql
-- Alertas e lista de compra (pedido do Gustavo em 24/12/2026).
-- Uma linha por SKU vendido nos 90 dias até a data do estoque Bling, com os saldos e a situação dele.
-- campeao: SKUs que somam 80% do faturamento desses 90 dias fora de FULL e Amazon FBA, que não saem do estoque do Bling.
-- vendas_90d e vendas_30d somam todos os canais, como na Reposição.
create or replace view public.v_lista_compra with (security_invoker = true) as
with ref as (
  select (select max(data_referencia) from public.estoque_bling)    as dia,
         (select max(data_referencia) from public.estoque_microvix) as dia_microvix
), v as (
  select i.codigo, max(i.descricao) as descricao, max(i.data_emissao)::date as ultima_venda,
         sum(i.quantidade) as vendas_90d,
         coalesce(sum(i.quantidade) filter (where i.data_emissao >= ref.dia - 29), 0) as vendas_30d,
         coalesce(sum(i.total) filter (where c.canal_principal is null), 0) as faturamento
  from public.vendas_itens i join public.canais c on c.nome = i.canal cross join ref
  where i.data_emissao >= ref.dia - 89 and i.data_emissao < ref.dia + 1 and i.codigo <> ''
  group by i.codigo
), curva as (
  select v.*, sum(faturamento) over (order by faturamento desc, codigo) - faturamento as acumulado_antes,
         sum(faturamento) over () as faturamento_geral
  from v where vendas_90d > 0
), b as (
  select codigo, max(produto) as produto, sum(quantidade) as saldo
  from public.estoque_bling where data_referencia = (select dia from ref) and codigo <> '' group by codigo
), m as (
  select codigo, nome, saldo from public.estoque_microvix
  where data_referencia = (select dia_microvix from ref)
)
select c.codigo, coalesce(b.produto, m.nome, c.descricao) as produto,
       c.faturamento > 0 and c.acumulado_antes < 0.8 * c.faturamento_geral as campeao,
       case when coalesce(b.saldo, 0) > 0 then 'Com saldo'
            when coalesce(m.saldo, 0) <= 0 then 'Comprar'
            when b.codigo is null then 'Fora da planilha do Bling'
            else 'Transferir' end as situacao,
       b.saldo as saldo_bling,               -- vazio = SKU não veio na planilha do Bling
       coalesce(m.saldo, 0) as saldo_microvix,
       c.vendas_90d, c.vendas_30d, c.ultima_venda,
       ref.dia as data_bling, ref.dia_microvix as data_microvix
from curva c cross join ref
left join b on b.codigo = c.codigo
left join m on m.codigo = c.codigo;

revoke all on public.v_lista_compra from anon;
grant select on public.v_lista_compra to authenticated;

-- >>> supabase/migrations/20261224000021_metas_canais.sql
-- Metas do mês por canal, com projeção de fechamento (pedido do Gustavo em 24/12/2026).
-- FULL conta na meta do Mercado Livre Customic e Amazon FBA na da Amazon (canais.canal_principal).
create table public.metas_canais (
  mes            date not null check (extract(day from mes) = 1),
  canal          text not null references public.canais (nome),
  valor          numeric(14,2) not null check (valor > 0),
  atualizado_por uuid references public.perfis (id) on delete set null default auth.uid(),
  atualizado_em  timestamptz not null default now(),
  primary key (mes, canal)
);
comment on column public.metas_canais.mes is 'Primeiro dia do mês da meta.';

alter table public.metas_canais enable row level security;
create policy "ler (usuário ativo)" on public.metas_canais for select to authenticated using (public.meu_papel() is not null);
create policy "editor/admin escrevem" on public.metas_canais for all to authenticated using (public.pode_editar()) with check (public.pode_editar());
revoke all on public.metas_canais from anon;
grant select, insert, update, delete on public.metas_canais to authenticated;

-- Tela Metas: realizado, meta e projeção de cada canal no mês.
-- Projeção = vendido até o último dia completo + média das últimas 4 semanas para cada dia da semana que falta.
-- O dia do upload fica fora da média: a planilha sobe de manhã, com o dia pela metade.
create or replace function public.painel_metas(p_mes date) returns jsonb
language sql stable security invoker set search_path = public as $$
with venda as (select max(data_emissao)::date ultima from vendas_itens),
per as (
  select m.mes, (m.mes + interval '1 month')::date - 1 as fim, (m.mes - interval '1 month')::date as mes_ant,
         (m.mes - interval '1 year')::date as ano_ant,
         least(v.ultima, (select max((enviado_em at time zone 'America/Sao_Paulo')::date) - 1 from uploads where tipo = 'vendas_bling')) as completo,
         date_trunc('month', now() at time zone 'America/Sao_Paulo')::date as mes_atual
  from (select date_trunc('month', p_mes)::date mes) m, venda v
), dia as (
  select coalesce(k.canal_principal, k.nome) canal, v.data_emissao::date dia, sum(v.total) total
  from vendas_itens v join canais k on k.nome = v.canal, per
  where (v.data_emissao >= least(per.mes_ant, per.completo - 27) and v.data_emissao < per.fim + 1)
     or (v.data_emissao >= per.ano_ant and v.data_emissao < per.ano_ant + interval '1 month')
  group by 1, 2
), falta as (   -- quantos de cada dia da semana ainda faltam no mês
  select extract(isodow from g) dow, count(*) n
  from per, generate_series(greatest(per.completo + 1, per.mes)::timestamp, per.fim::timestamp, interval '1 day') g group by 1
), soma as (
  select d.canal,
         coalesce(sum(d.total) filter (where d.dia between per.mes and per.fim), 0) realizado,
         coalesce(sum(d.total) filter (where d.dia between per.mes and least(per.completo, per.fim)), 0) ate_completo,
         coalesce(sum(d.total) filter (where d.dia >= per.mes_ant and d.dia < per.mes), 0) mes_anterior,
         coalesce(sum(d.total) filter (where d.dia >= per.ano_ant and d.dia < per.ano_ant + interval '1 month'), 0) ano_anterior,
         coalesce(sum(d.total / 4 * f.n) filter (where d.dia > per.completo - 28 and d.dia <= per.completo), 0) restante
  from dia d cross join per left join falta f on f.dow = extract(isodow from d.dia) group by 1
), lista as (
  select k.nome, k.ordem, mt.valor meta, coalesce(s.realizado, 0) realizado, coalesce(s.mes_anterior, 0) mes_anterior,
         coalesce(s.ano_anterior, 0) ano_anterior,
         case when per.mes <= per.mes_atual then greatest(coalesce(s.realizado, 0), round(coalesce(s.ate_completo + s.restante, 0), 2)) end projecao
  from canais k cross join per
  left join soma s on s.canal = k.nome
  left join metas_canais mt on mt.canal = k.nome and mt.mes = per.mes
  -- Canais em uso: com meta ou venda no mês, com venda nos últimos 6 meses, ou novos, ainda sem venda
  where k.canal_principal is null and (mt.valor is not null or s.realizado <> 0 or (k.ativo and (
    exists (select 1 from vendas_itens v where v.canal = k.nome and v.data_emissao >= current_date - interval '6 months')
    or not exists (select 1 from vendas_itens v where v.canal = k.nome))))
)
select jsonb_build_object(
  'mes', per.mes, 'mes_atual', per.mes_atual, 'ultima_venda', venda.ultima,
  'dias_restantes', (select coalesce(sum(n), 0) from falta),
  'canais', (select coalesce(jsonb_agg(jsonb_build_object('canal', l.nome, 'meta', l.meta, 'realizado', l.realizado,
      'projecao', l.projecao, 'mes_anterior', l.mes_anterior, 'ano_anterior', l.ano_anterior,
      'inclui', (select coalesce(jsonb_agg(f.nome order by f.ordem), '[]') from canais f where f.canal_principal = l.nome and f.ativo))
    order by l.ordem, l.nome), '[]') from lista l))
from per, venda
$$;

-- Grava as metas do mês de uma vez. p_metas: [{"canal": "...", "valor": 1000}]; valor vazio apaga a meta do canal.
create or replace function public.salvar_metas_canais(p_mes date, p_metas jsonb) returns void
language plpgsql security invoker set search_path = public as $$
declare v_mes date := date_trunc('month', p_mes)::date;
begin
  if not public.pode_editar() then raise exception 'Sem permissão para alterar metas'; end if;
  if v_mes is null then raise exception 'Informe o mês das metas'; end if;
  if exists (select 1 from jsonb_array_elements(p_metas) r where (r ->> 'valor')::numeric <= 0) then
    raise exception 'A meta precisa ser maior que zero';
  end if;
  delete from metas_canais m using jsonb_array_elements(p_metas) r
    where m.mes = v_mes and m.canal = r ->> 'canal' and r ->> 'valor' is null;
  insert into metas_canais (mes, canal, valor)
    select v_mes, r ->> 'canal', (r ->> 'valor')::numeric from jsonb_array_elements(p_metas) r where r ->> 'valor' is not null
  on conflict (mes, canal) do update set valor = excluded.valor, atualizado_por = auth.uid(), atualizado_em = now()
    where metas_canais.valor <> excluded.valor;
end $$;

revoke execute on function public.painel_metas(date), public.salvar_metas_canais(date, jsonb) from public, anon;
grant execute on function public.painel_metas(date), public.salvar_metas_canais(date, jsonb) to authenticated;

-- >>> supabase/migrations/20261224000022_lucro.sql
-- Base do lucro real por canal e produto (pedido do Gustavo em 24/12/2026), em espera até os custos ficarem completos.
-- Vazio = ainda não informado, diferente de zero. Sem algum dado, o lucro fica vazio em vez de sair maior do que é.

create table public.custos_produtos (
  codigo         text primary key,
  custo          numeric(14,2) not null check (custo >= 0),
  atualizado_em  timestamptz not null default now()
);
comment on table public.custos_produtos is 'Custo completo por peça de cada SKU, usado no lucro. Não vem das notas do Bling: é informado na tela Lucro.';

create table public.taxas_canais (
  canal          text primary key references public.canais (nome),
  comissao_pct   numeric(5,2) check (comissao_pct between 0 and 100),
  taxa_peca      numeric(14,2) check (taxa_peca >= 0),
  frete_pedido   numeric(14,2) check (frete_pedido >= 0),
  imposto_pct    numeric(5,2) check (imposto_pct between 0 and 100),
  anuncios_pct   numeric(5,2) check (anuncios_pct between 0 and 100),
  atualizado_em  timestamptz not null default now()
);
comment on table public.taxas_canais is 'Custos médios de venda por canal. Comissão incide na venda sem o frete; imposto e anúncios, na venda total.';
comment on column public.taxas_canais.frete_pedido is 'Frete médio que a Customic paga por pedido, dividido entre as peças do pedido.';

insert into public.parametros values
  ('lucro_liberado', 0, 'Tela Lucro: 0 = em espera (não calcula lucro), 1 = liberada');

alter table public.custos_produtos enable row level security;
alter table public.taxas_canais enable row level security;
do $$
declare t text;
begin
  foreach t in array array['custos_produtos','taxas_canais'] loop
    execute format('create policy "ler (usuário ativo)" on public.%I for select to authenticated using (public.meu_papel() is not null)', t);
    execute format('create policy "editor/admin escrevem" on public.%I for all to authenticated using (public.pode_editar()) with check (public.pode_editar())', t);
  end loop;
end $$;
revoke all on public.custos_produtos, public.taxas_canais from anon;
grant select, insert, update, delete on public.custos_produtos, public.taxas_canais to authenticated;

-- Tela Lucro: o que falta informar e, só depois de liberado, o lucro de cada canal e produto.
-- Um canal ou produto com qualquer dado faltando volta com lucro vazio.
create or replace function public.painel_lucro(p_inicio date, p_fim date) returns jsonb
language sql stable security invoker set search_path = public as $$
with lib as (
  select coalesce((select valor = 1 from parametros where chave = 'lucro_liberado'), false) as ok
), itens as (
  select v.numero, v.serie, v.codigo, v.descricao, v.canal, v.data_emissao, v.quantidade, v.total,
         c.custo * v.quantidade as custo,
         t.comissao_pct / 100 * (v.total - v.frete) + t.taxa_peca * v.quantidade as comissao,
         t.frete_pedido * v.quantidade / nullif(sum(v.quantidade) over (partition by v.numero, v.serie), 0) as frete,
         t.imposto_pct / 100 * v.total as imposto,
         t.anuncios_pct / 100 * v.total as anuncios
  from vendas_itens v
  left join custos_produtos c on c.codigo = v.codigo
  left join taxas_canais t on t.canal = v.canal
  where v.data_emissao >= p_inicio and v.data_emissao < p_fim + 1
), calc as (
  select *, total - custo - comissao - frete - imposto - anuncios as lucro from itens
), bling as (   -- último custo que veio numa nota, só para consulta
  select distinct on (codigo) codigo, preco_custo from vendas_itens
  where preco_custo > 0 order by codigo, data_emissao desc
), por_canal as (
  select canal, sum(total) faturamento, count(distinct (numero, serie)) pedidos, sum(quantidade) unidades,
         count(distinct codigo) filter (where custo is null) produtos_sem_custo,
         sum(custo) custo, sum(comissao) comissao, sum(frete) frete, sum(imposto) imposto, sum(anuncios) anuncios,
         case when count(lucro) = count(*) then sum(lucro) end lucro
  from calc group by 1
), por_produto as (
  select codigo, max(descricao) produto, sum(quantidade) unidades, sum(total) faturamento,
         case when count(lucro) = count(*) then sum(lucro) end lucro
  from calc group by 1
)
select jsonb_build_object(
  'liberado', (select ok from lib),
  'ultima_venda', (select max(data_emissao)::date from vendas_itens),
  'canais', (select coalesce(jsonb_agg(x order by x.faturamento desc, x.canal), '[]') from (
      select p.canal, p.faturamento, p.pedidos, p.unidades, p.produtos_sem_custo,
             t.comissao_pct, t.taxa_peca, t.frete_pedido, t.imposto_pct, t.anuncios_pct,
             case when lib.ok and p.lucro is not null then jsonb_build_object('custo', p.custo, 'comissao', p.comissao,
               'frete', p.frete, 'imposto', p.imposto, 'anuncios', p.anuncios, 'lucro', p.lucro) end as resultado
      from por_canal p cross join lib left join taxas_canais t on t.canal = p.canal) x),
  'produtos', (select coalesce(jsonb_agg(x order by x.faturamento desc, x.codigo), '[]') from (
      select p.codigo, p.produto, p.unidades, p.faturamento, b.preco_custo as custo_bling, c.custo,
             case when lib.ok then p.lucro end as lucro
      from por_produto p cross join lib
      left join bling b on b.codigo = p.codigo
      left join custos_produtos c on c.codigo = p.codigo) x))
$$;
revoke execute on function public.painel_lucro(date, date) from public, anon;
grant execute on function public.painel_lucro(date, date) to authenticated;

-- >>> supabase/migrations/20261224000023_lucro_frete_pct.sql
-- Lucro: frete também em % da venda (o Gustavo passou o do Mercado Livre assim em 24/12/2026).
-- Basta um dos dois fretes; com os dois preenchidos, eles se somam.
alter table public.taxas_canais add column frete_pct numeric(5,2) check (frete_pct between 0 and 100);
comment on column public.taxas_canais.frete_pct is 'Frete médio que a Customic paga, em % da venda sem o frete cobrado do cliente.';
comment on table public.taxas_canais is 'Custos médios de venda por canal. Comissão e frete em % incidem na venda sem o frete; imposto e anúncios, na venda total.';

create or replace function public.painel_lucro(p_inicio date, p_fim date) returns jsonb
language sql stable security invoker set search_path = public as $$
with lib as (
  select coalesce((select valor = 1 from parametros where chave = 'lucro_liberado'), false) as ok
), itens as (
  select v.numero, v.serie, v.codigo, v.descricao, v.canal, v.data_emissao, v.quantidade, v.total,
         c.custo * v.quantidade as custo,
         t.comissao_pct / 100 * (v.total - v.frete) + t.taxa_peca * v.quantidade as comissao,
         case when t.frete_pct is not null or t.frete_pedido is not null then
           coalesce(t.frete_pct, 0) / 100 * (v.total - v.frete)
           + coalesce(t.frete_pedido, 0) * v.quantidade / nullif(sum(v.quantidade) over (partition by v.numero, v.serie), 0) end as frete,
         t.imposto_pct / 100 * v.total as imposto,
         t.anuncios_pct / 100 * v.total as anuncios
  from vendas_itens v
  left join custos_produtos c on c.codigo = v.codigo
  left join taxas_canais t on t.canal = v.canal
  where v.data_emissao >= p_inicio and v.data_emissao < p_fim + 1
), calc as (
  select *, total - custo - comissao - frete - imposto - anuncios as lucro from itens
), bling as (   -- último custo que veio numa nota, só para consulta
  select distinct on (codigo) codigo, preco_custo from vendas_itens
  where preco_custo > 0 order by codigo, data_emissao desc
), por_canal as (
  select canal, sum(total) faturamento, count(distinct (numero, serie)) pedidos, sum(quantidade) unidades,
         count(distinct codigo) filter (where custo is null) produtos_sem_custo,
         sum(custo) custo, sum(comissao) comissao, sum(frete) frete, sum(imposto) imposto, sum(anuncios) anuncios,
         case when count(lucro) = count(*) then sum(lucro) end lucro
  from calc group by 1
), por_produto as (
  select codigo, max(descricao) produto, sum(quantidade) unidades, sum(total) faturamento,
         case when count(lucro) = count(*) then sum(lucro) end lucro
  from calc group by 1
)
select jsonb_build_object(
  'liberado', (select ok from lib),
  'ultima_venda', (select max(data_emissao)::date from vendas_itens),
  'canais', (select coalesce(jsonb_agg(x order by x.faturamento desc, x.canal), '[]') from (
      select p.canal, p.faturamento, p.pedidos, p.unidades, p.produtos_sem_custo,
             t.comissao_pct, t.taxa_peca, t.frete_pct, t.frete_pedido, t.imposto_pct, t.anuncios_pct,
             case when lib.ok and p.lucro is not null then jsonb_build_object('custo', p.custo, 'comissao', p.comissao,
               'frete', p.frete, 'imposto', p.imposto, 'anuncios', p.anuncios, 'lucro', p.lucro) end as resultado
      from por_canal p cross join lib left join taxas_canais t on t.canal = p.canal) x),
  'produtos', (select coalesce(jsonb_agg(x order by x.faturamento desc, x.codigo), '[]') from (
      select p.codigo, p.produto, p.unidades, p.faturamento, b.preco_custo as custo_bling, c.custo,
             case when lib.ok then p.lucro end as lucro
      from por_produto p cross join lib
      left join bling b on b.codigo = p.codigo
      left join custos_produtos c on c.codigo = p.codigo) x))
$$;
