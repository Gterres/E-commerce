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

