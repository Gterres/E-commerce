"use client";
import { Fragment, useEffect, useMemo, useRef, useState } from "react";
import { ResponsiveContainer, ComposedChart, Line, ReferenceLine, XAxis, YAxis, Tooltip, CartesianGrid } from "recharts";
import { supabase } from "@/lib/supabase";
import { Titulo } from "@/components/Titulo";
import { Cartao, Alternar } from "@/components/Cartao";
import { VendasDoProduto } from "@/components/VendasDoProduto";
import { intervalo, type Preset } from "@/lib/periodo";
import { ALERTA_DIAS, FILTROS_ESTOQUE, comDias, resumoDaClasse, type Classe, type Criterio, type FiltroEstoque, type LinhaAbc, type PainelAbc } from "@/lib/abc";
import { moeda, numero, dataBR } from "@/lib/format";

type Col = "posicao" | "codigo" | "produto" | "faturamento" | "unidades" | "participacao" | "acumulado" | "saldo_bling" | "dias_bling" | "saldo_microvix" | "dias_total";
const RITMO = "no ritmo dos 90 dias até a data do estoque Bling, sem FULL e Amazon FBA";
const COLUNAS: { id: Col; nome: string; num?: boolean; dica?: string }[] = [
  { id: "posicao", nome: "Classe", dica: "Ordena pela posição na curva" }, { id: "codigo", nome: "Código" }, { id: "produto", nome: "Produto" },
  { id: "faturamento", nome: "Vendido", num: true }, { id: "unidades", nome: "Peças", num: true },
  { id: "participacao", nome: "% do total", num: true }, { id: "acumulado", nome: "% acumulado", num: true, dica: "Este produto somado a todos os que vendem mais que ele" },
  { id: "saldo_bling", nome: "Saldo Bling", num: true }, { id: "dias_bling", nome: "Dias no Bling", num: true, dica: `Quantos dias o saldo do Bling dura ${RITMO}` },
  { id: "saldo_microvix", nome: "Saldo Microvix", num: true }, { id: "dias_total", nome: "Dias com Microvix", num: true, dica: `Quantos dias duram o Bling e o Microvix juntos ${RITMO}` },
];
const CLASSES: { c: Classe; desc: string }[] = [
  { c: "A", desc: "Essenciais: somam 80% das vendas" }, { c: "B", desc: "Intermediários: os 15% seguintes" }, { c: "C", desc: "Cauda: os últimos 5%" },
];
const PROPRIO = "__proprio";
const LINHAS_INICIAIS = 200;
const pct1 = (v: number) => `${Number(v).toLocaleString("pt-BR", { minimumFractionDigits: 1, maximumFractionDigits: 1 })}%`;
const plural = (n: number) => `${numero(n)} ${n === 1 ? "produto" : "produtos"}`;

const Dias = ({ v }: { v: number | null }) => v === null ? <span className="cartao-sub">–</span>
  : <span className={v === 0 ? "dias-zerado" : v <= ALERTA_DIAS ? "dias-pouco" : ""}>{numero(v)}</span>;
const Dica = ({ active, payload }: { active?: boolean; payload?: { payload: LinhaAbc }[] }) => {
  const p = payload?.[0]?.payload;
  if (!active || !p?.codigo) return null;
  return (
    <div className="cartao" style={{ padding: "8px 12px", fontSize: 12, maxWidth: 280 }}>
      <div className="cartao-sub">{numero(p.posicao)}º · classe {p.classe} · {p.codigo}</div><div>{p.produto}</div>
      <strong>{pct1(p.acumulado)} acumulado</strong>
    </div>
  );
};

export default function CurvaAbc() {
  const [preset, setPreset] = useState<Preset>("90d");
  const [[inicio, fim], setPeriodo] = useState<[string, string]>(() => intervalo("90d", new Date()));
  const [criterio, setCriterio] = useState<Criterio>("faturamento");
  const [canal, setCanal] = useState("");
  const [nomesProprios, setNomesProprios] = useState<string[]>([]);
  const [dados, setDados] = useState<PainelAbc | null>(null);
  const [carregando, setCarregando] = useState(true);
  const [erro, setErro] = useState(false);
  const [classe, setClasse] = useState<Classe | null>(null);
  const [estoque, setEstoque] = useState<FiltroEstoque>("todos");
  const [busca, setBusca] = useState("");
  const [ordem, setOrdem] = useState<{ col: Col; asc: boolean }>({ col: "posicao", asc: true });
  const [verTodas, setVerTodas] = useState(false);
  const [aberto, setAberto] = useState<string | null>(null);
  const pedido = useRef(0);

  useEffect(() => {
    supabase.from("canais").select("nome").is("canal_principal", null).then(({ data }) => setNomesProprios((data || []).map((c) => c.nome)));
  }, []);
  const canais = useMemo(() => (canal === PROPRIO ? nomesProprios : canal ? [canal] : null), [canal, nomesProprios]);

  const periodoValido = !!inicio && !!fim && inicio <= fim;
  // Só a resposta do último pedido vale
  useEffect(() => {
    if (!periodoValido) return;
    const este = ++pedido.current;
    setCarregando(true);
    supabase.rpc("painel_abc", { p_inicio: inicio, p_fim: fim, p_criterio: criterio, p_canais: canais }).then(({ data, error }) => {
      if (este !== pedido.current) return;
      setErro(!!error);
      if (!error) setDados(data as PainelAbc);
      setCarregando(false);
    });
  }, [inicio, fim, criterio, canais, periodoValido]);

  function escolherPreset(p: Preset) {
    setPreset(p);
    if (p !== "custom") setPeriodo(intervalo(p, new Date()));
  }

  const produtos = useMemo(() => (dados?.produtos || []).map(comDias), [dados]);
  const resumos = useMemo(() => CLASSES.map((k) => ({ ...k, ...resumoDaClasse(produtos, k.c) })), [produtos]);
  const visiveis = useMemo(() => {
    const termos = busca.toLowerCase().split(/\s+/).filter(Boolean);
    return produtos
      .filter((p) => (!classe || p.classe === classe) && FILTROS_ESTOQUE[estoque].vale(p) && termos.every((w) => `${p.codigo} ${p.produto ?? ""}`.toLowerCase().includes(w)))
      .sort((a, b) => {
        const x = a[ordem.col], y = b[ordem.col];
        if (x === null || y === null) return x === y ? a.posicao - b.posicao : x === null ? 1 : -1; // sem valor fica sempre no fim
        const r = typeof x === "number" && typeof y === "number" ? x - y : String(x).localeCompare(String(y), "pt-BR", { numeric: true });
        return (ordem.asc ? r : -r) || a.posicao - b.posicao;
      });
  }, [produtos, classe, estoque, busca, ordem]);

  function exportar() {
    const num = (v: number | null) => (v === null ? "" : String(Math.round(Number(v) * 100) / 100).replace(".", ","));
    const linhas = [["Posição", ...COLUNAS.map((c) => c.nome)], ...visiveis.map((p) => [String(p.posicao), p.classe, p.codigo, p.produto ?? "", num(p.faturamento), num(p.unidades),
      num(p.participacao), num(p.acumulado), num(p.saldo_bling), num(p.dias_bling), num(p.saldo_microvix), num(p.dias_total)])];
    const a = document.createElement("a");
    a.href = URL.createObjectURL(new Blob(["\uFEFF" + linhas.map((l) => l.map((c) => `"${c.replace(/"/g, '""')}"`).join(";")).join("\r\n")], { type: "text/csv;charset=utf-8" }));
    a.download = `curva_abc_${inicio}_a_${fim}.csv`; a.click();
  }

  const nomesCanais = dados?.canais.map((c) => c.nome) || [];
  return (
    <>
      <div className="topo">
        <Titulo leve="Curva" forte="ABC" sub={dados?.ultima_venda ? `Vendas até ${dataBR(dados.ultima_venda)}${dados.data_bling ? ` · Estoque Bling de ${dataBR(dados.data_bling)}` : ""}${dados.data_microvix ? ` · Microvix de ${dataBR(dados.data_microvix)}` : ""}` : undefined} />
        <div style={{ display: "flex", flexDirection: "column", gap: 10, alignItems: "flex-end" }}>
          <Alternar<Preset> valor={preset} onChange={escolherPreset} opcoes={[
            { v: "30d", nome: "30 dias" }, { v: "90d", nome: "90 dias" }, { v: "6m", nome: "6 meses" }, { v: "12m", nome: "12 meses" }, { v: "custom", nome: "Período" }]} />
          {preset === "custom" && (
            <div className="acoes">
              <input type="date" aria-label="De" className="campo" style={{ width: 160 }} value={inicio} onChange={(e) => setPeriodo([e.target.value, fim])} />
              <span className="cartao-sub">até</span>
              <input type="date" aria-label="Até" className="campo" style={{ width: 160 }} value={fim} onChange={(e) => setPeriodo([inicio, e.target.value])} />
            </div>
          )}
          {!periodoValido && <div role="alert" className="cartao-sub" style={{ color: "#C2364F" }}>Escolha as duas datas, com a primeira antes da segunda.</div>}
          <div className="acoes">
            <select className="campo" style={{ width: 270 }} aria-label="Canal" value={canal} onChange={(e) => setCanal(e.target.value)}>
              <option value="">Todos os canais</option>
              {nomesProprios.length > 0 && <option value={PROPRIO}>Todos, menos FULL e Amazon FBA</option>}
              {canal && canal !== PROPRIO && !nomesCanais.includes(canal) && <option value={canal}>{canal}</option>}
              {nomesCanais.map((n) => <option key={n} value={n}>{n}</option>)}</select>
            <Alternar<Criterio> valor={criterio} onChange={setCriterio} opcoes={[{ v: "faturamento", nome: "Por valor" }, { v: "unidades", nome: "Por peças" }]} />
          </div>
        </div>
      </div>
      {erro && <div role="alert" className="aviso erro" style={{ marginBottom: 20 }}>Não foi possível carregar a curva ABC. Atualize a página.</div>}

      {!dados ? carregando && <div className="vazio">Carregando…</div> : (
        <div className={`grade ${carregando ? "carregando" : ""}`}>
          {resumos.map((r) => (
            <Cartao key={r.c} classe="c4" expansivel={false} selecionado={classe === r.c} onClick={() => setClasse(classe === r.c ? null : r.c)}>
              <button className="onda-nome" aria-pressed={classe === r.c}><span className={`classe classe-${r.c}`}>{r.c}</span>{plural(r.produtos)}</button>
              <div className="cartao-sub">{r.desc}</div>
              <div className="kpi-valor">{criterio === "faturamento" ? moeda(r.faturamento) : `${numero(r.unidades)} peças`}</div>
              <div className="cartao-sub">{pct1(r.participacao)} do total · {numero(r.zerados)} {r.zerados === 1 ? "zerado" : "zerados"} no Bling, {numero(r.semNada)} sem saldo também no Microvix</div>
            </Cartao>
          ))}

          {produtos.length > 1 && (
            <Cartao classe="c12" expansivel={false} titulo={`Quanto os produtos somam ${criterio === "faturamento" ? "do faturamento" : "das peças vendidas"}`}
              sub="Do que mais vende para o que menos vende, em % acumulado">
              <div style={{ height: 230 }}>
                <ResponsiveContainer>
                  <ComposedChart data={produtos} margin={{ top: 22, right: 16 }}>
                    <CartesianGrid vertical={false} stroke="#E1E5EC" />
                    <XAxis dataKey="posicao" type="number" domain={[1, produtos.length]} tick={{ fontSize: 11, fill: "#8A94A6" }} axisLine={false} tickLine={false}
                      tickFormatter={(v: number) => `${numero(v)}º`} />
                    <YAxis domain={[0, 100]} ticks={[0, 20, 40, 60, 80, 100]} tick={{ fontSize: 11, fill: "#8A94A6" }} axisLine={false} tickLine={false} width={44} tickFormatter={(v: number) => `${v}%`} />
                    <Tooltip content={<Dica />} />
                    {resumos.slice(0, 2).map((r, i) => {
                      const ate = r.produtos + (i ? resumos[0].produtos : 0);
                      return r.produtos > 0 && ate < produtos.length && <ReferenceLine key={r.c} x={ate} stroke="#8A94A6" strokeDasharray="4 4"
                        label={{ value: `fim da ${r.c}`, position: "top", fontSize: 11, fill: "#2B3A55" }} />;
                    })}
                    <Line dataKey="acumulado" stroke="#3AA7E3" strokeWidth={2} dot={false} isAnimationActive={false} />
                  </ComposedChart>
                </ResponsiveContainer>
              </div>
            </Cartao>
          )}

          <Cartao classe="c12" expansivel={false} titulo={classe ? `Classe ${classe}` : "Todos os produtos"}
            sub={`${plural(visiveis.length)} · clique em um produto para ver cada venda`}
            acoes={<><input className="campo" style={{ width: 210 }} placeholder="Buscar código, produto…" aria-label="Buscar na lista" value={busca} onChange={(e) => setBusca(e.target.value)} />
              <select className="campo" style={{ width: 290 }} aria-label="Situação do estoque" value={estoque} onChange={(e) => setEstoque(e.target.value as FiltroEstoque)}>
                {(Object.keys(FILTROS_ESTOQUE) as FiltroEstoque[]).map((f) => <option key={f} value={f}>{FILTROS_ESTOQUE[f].nome}</option>)}</select>
              <button className="botao" onClick={exportar} disabled={!visiveis.length}>Exportar CSV</button></>}>
            <div className="rolagem" style={{ maxHeight: 640 }}>
              <table className="tabela">
                <thead><tr>{COLUNAS.map((c) => (
                  <th key={c.id} className={c.num ? "num" : ""} title={c.dica}
                    onClick={() => setOrdem({ col: c.id, asc: ordem.col === c.id ? !ordem.asc : ["posicao", "dias_bling", "dias_total"].includes(c.id) })}>
                    {c.nome}{ordem.col === c.id ? (ordem.asc ? " ▲" : " ▼") : ""}</th>))}</tr></thead>
                <tbody>{visiveis.slice(0, verTodas ? undefined : LINHAS_INICIAIS).map((p) => (
                  <Fragment key={p.codigo}>
                    <tr style={{ cursor: "pointer" }} onClick={() => setAberto(aberto === p.codigo ? null : p.codigo)}>
                      <td style={{ whiteSpace: "nowrap" }}><span className={`classe classe-${p.classe}`}>{p.classe}</span> <span className="cartao-sub">{numero(p.posicao)}º</span></td>
                      <td><button className="abre-linha" aria-expanded={aberto === p.codigo}>{aberto === p.codigo ? "▾" : "▸"} {p.codigo}</button></td>
                      <td>{p.produto}</td><td className="num" style={{ fontWeight: 700, whiteSpace: "nowrap" }}>{moeda(p.faturamento)}</td><td className="num">{numero(p.unidades)}</td>
                      <td className="num">{pct1(p.participacao)}</td><td className="num">{pct1(p.acumulado)}</td>
                      <td className="num">{p.saldo_bling === null ? <span className="cartao-sub" title="Não está na planilha do Bling">–</span> : numero(p.saldo_bling)}</td>
                      <td className="num"><Dias v={p.dias_bling} /></td>
                      <td className="num">{numero(p.saldo_microvix)}</td><td className="num"><Dias v={p.dias_total} /></td></tr>
                    {aberto === p.codigo && periodoValido && <tr><td colSpan={COLUNAS.length} style={{ padding: "8px 24px 20px" }}>
                      <VendasDoProduto codigo={p.codigo} inicio={inicio} fim={fim} canais={canais} /></td></tr>}
                  </Fragment>
                ))}</tbody>
              </table>
              {!verTodas && visiveis.length > LINHAS_INICIAIS && <div className="vazio"><button className="botao" onClick={() => setVerTodas(true)}>Mostrar todos os {plural(visiveis.length)}</button></div>}
              {!visiveis.length && <div className="vazio">{produtos.length ? "Nenhum produto encontrado." : "Nenhuma venda no período."}</div>}
            </div>
            <div className="cartao-sub" style={{ marginTop: 12 }}>Dias de estoque = saldo ÷ média de venda por dia, {RITMO}. O traço indica produto sem venda nesse prazo ou fora da planilha do Bling.</div>
          </Cartao>
        </div>
      )}
    </>
  );
}
