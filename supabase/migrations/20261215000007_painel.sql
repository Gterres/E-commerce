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
