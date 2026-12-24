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
