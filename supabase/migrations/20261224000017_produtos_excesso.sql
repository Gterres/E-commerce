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
