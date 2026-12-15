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
