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
