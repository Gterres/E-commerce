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
