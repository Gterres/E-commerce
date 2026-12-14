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
