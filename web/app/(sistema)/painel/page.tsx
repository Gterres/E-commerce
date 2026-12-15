"use client";
import { useCallback, useEffect, useMemo, useState } from "react";
import {
  ResponsiveContainer, BarChart, Bar, XAxis, YAxis, Tooltip, CartesianGrid, PieChart, Pie, Cell,
} from "recharts";
import { supabase } from "@/lib/supabase";
import { Titulo } from "@/components/Titulo";
import { Cartao, Alternar } from "@/components/Cartao";
import { Anel } from "@/components/Anel";
import { CORES, moeda, moedaCurta, numero, variacao, isoDia, diaBR, dataBR } from "@/lib/format";

type Painel = {
  kpis: { faturamento: number; pedidos: number; unidades: number; custo: number; faturamento_com_custo?: number; faturamento_anterior: number; pedidos_anterior: number };
  agrupamento?: "dia" | "mes";
  por_dia: { dia: string; faturamento: number; pedidos: number }[];
  por_canal: { canal: string; faturamento: number; pedidos: number; unidades: number }[];
  por_uf: { uf: string; faturamento: number; pedidos: number }[];
  top_produtos: { codigo: string; descricao: string; unidades: number; faturamento: number }[];
  periodo_dados: { min: string | null; max: string | null };
};
type Pedido = { numero: number; serie: string; data_emissao: string; canal: string; cliente: string; uf: string; itens: number; unidades: number; valor_total_pedido: number };
type Metrica = "faturamento" | "pedidos" | "ticket";
type Preset = "7d" | "30d" | "mes" | "mes_ant" | "ano" | "12m" | "tudo" | "custom";

function intervalo(p: Preset, ref: Date): [string, string] {
  const d = new Date(ref);
  if (p === "7d") { const i = new Date(d); i.setDate(d.getDate() - 6); return [isoDia(i), isoDia(d)]; }
  if (p === "30d") { const i = new Date(d); i.setDate(d.getDate() - 29); return [isoDia(i), isoDia(d)]; }
  if (p === "mes_ant") { const i = new Date(d.getFullYear(), d.getMonth() - 1, 1); const f = new Date(d.getFullYear(), d.getMonth(), 0); return [isoDia(i), isoDia(f)]; }
  if (p === "ano") return [isoDia(new Date(d.getFullYear(), 0, 1)), isoDia(d)];
  if (p === "12m") return [isoDia(new Date(d.getFullYear() - 1, d.getMonth() + 1, 1)), isoDia(d)];
  if (p === "tudo") return ["2020-01-01", isoDia(d)];
  return [isoDia(new Date(d.getFullYear(), d.getMonth(), 1)), isoDia(d)];
}

const Dica = ({ active, payload, label, fmt }: { active?: boolean; payload?: { value: number; name: string }[]; label?: string; fmt: (v: number) => string }) =>
  active && payload?.length ? (
    <div className="cartao" style={{ padding: "8px 12px", fontSize: 12 }}>
      <div style={{ color: "var(--texto-suave)" }}>{label}</div><strong>{fmt(payload[0].value)}</strong>
    </div>
  ) : null;

export default function PainelVendas() {
  const [preset, setPreset] = useState<Preset>("mes");
  const [[inicio, fim], setPeriodo] = useState<[string, string]>(() => intervalo("mes", new Date()));
  const [canais, setCanais] = useState<string[]>([]);
  const [ufs, setUfs] = useState<string[]>([]);
  const [dados, setDados] = useState<Painel | null>(null);
  const [erro, setErro] = useState<string | null>(null);
  const [carregando, setCarregando] = useState(true);
  const [metrica, setMetrica] = useState<Metrica>("faturamento");
  const [ordemProd, setOrdemProd] = useState<"faturamento" | "unidades">("faturamento");
  const [pedidos, setPedidos] = useState<Pedido[] | null>(null);
  const [busca, setBusca] = useState("");

  const filtros = useMemo(() => ({
    p_inicio: inicio, p_fim: fim, p_canais: canais.length ? canais : null, p_ufs: ufs.length ? ufs : null,
  }), [inicio, fim, canais, ufs]);

  const carregar = useCallback(async () => {
    setCarregando(true); setErro(null);
    const { data, error } = await supabase.rpc("painel_vendas", filtros);
    if (error) setErro(error.message); else setDados(data as Painel);
    setCarregando(false);
    setPedidos(null);
  }, [filtros]);
  useEffect(() => { carregar(); }, [carregar]);

  function escolherPreset(p: Preset) {
    setPreset(p);
    if (p === "tudo" && dados?.periodo_dados?.min) setPeriodo([dados.periodo_dados.min, isoDia(new Date())]);
    else if (p !== "custom") setPeriodo(intervalo(p, new Date()));
  }
  const alterna = (lista: string[], v: string) => (lista.includes(v) ? lista.filter((x) => x !== v) : [...lista, v]);

  async function verPedidos() {
    const { data } = await supabase.rpc("lista_pedidos", { ...filtros, p_limite: 2000 });
    setPedidos((data as Pedido[]) || []);
  }

  const k = dados?.kpis;
  const ticket = k && k.pedidos ? k.faturamento / k.pedidos : 0;
  const ticketAnt = k && k.pedidos_anterior ? k.faturamento_anterior / k.pedidos_anterior : 0;
  const fatCusto = k ? (k.faturamento_com_custo ?? k.faturamento) : 0;
  const margem = fatCusto ? ((fatCusto - (k?.custo || 0)) / fatCusto) * 100 : 0;
  const porMes = dados?.agrupamento === "mes";
  const MESES = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"];
  const serie = (dados?.por_dia || []).map((d) => ({
    dia: porMes ? `${MESES[Number(d.dia.slice(5, 7)) - 1]}/${d.dia.slice(2, 4)}` : diaBR(d.dia), iso: d.dia, valor: metrica === "faturamento" ? d.faturamento : metrica === "pedidos" ? d.pedidos : d.pedidos ? d.faturamento / d.pedidos : 0,
  }));
  const fmtMetrica = metrica === "pedidos" ? numero : moeda;
  const totalCanais = (dados?.por_canal || []).reduce((s, c) => s + Number(c.faturamento), 0);
  const maxUf = Math.max(1, ...(dados?.por_uf || []).map((u) => Number(u.faturamento)));
  const produtos = [...(dados?.top_produtos || [])].sort((a, b) => Number(b[ordemProd]) - Number(a[ordemProd]));
  const maxProd = Math.max(1, ...produtos.map((p) => Number(p[ordemProd])));
  const pedidosFiltrados = (pedidos || []).filter((p) =>
    !busca || `${p.numero} ${p.cliente} ${p.canal} ${p.uf}`.toLowerCase().includes(busca.toLowerCase()));

  const Delta = ({ a, b }: { a: number; b: number }) => {
    const v = variacao(a, b);
    if (v === null) return <span className="delta">sem comparação</span>;
    return <span className={`delta ${v >= 0 ? "sobe" : "desce"}`}>{v >= 0 ? "▲" : "▼"} {Math.abs(v).toFixed(1)}% vs período anterior</span>;
  };

  return (
    <>
      <div className="topo">
        <Titulo leve="Painel de" forte="Vendas"
          sub={dados?.periodo_dados?.max ? `Dados de ${dataBR(dados.periodo_dados.min!)} a ${dataBR(dados.periodo_dados.max)}` : undefined} />
        <div style={{ display: "flex", flexDirection: "column", gap: 10, alignItems: "flex-end" }}>
          <Alternar<Preset> valor={preset} onChange={escolherPreset} opcoes={[
            { v: "7d", nome: "7 dias" }, { v: "30d", nome: "30 dias" }, { v: "mes", nome: "Mês atual" },
            { v: "mes_ant", nome: "Mês anterior" }, { v: "ano", nome: "Ano" }, { v: "12m", nome: "12 meses" }, { v: "tudo", nome: "Tudo" }, { v: "custom", nome: "Período" },
          ]} />
          {preset === "custom" && (
            <div className="acoes">
              <input type="date" className="campo" style={{ width: 160 }} value={inicio} onChange={(e) => setPeriodo([e.target.value, fim])} />
              <span className="cartao-sub">até</span>
              <input type="date" className="campo" style={{ width: 160 }} value={fim} onChange={(e) => setPeriodo([inicio, e.target.value])} />
            </div>
          )}
        </div>
      </div>

      {(canais.length > 0 || ufs.length > 0) && (
        <div className="acoes" style={{ marginBottom: 20, flexWrap: "wrap" }}>
          <span className="cartao-sub">Filtros:</span>
          {canais.map((c) => <span key={c} className="pilula">{c}<button onClick={() => setCanais(alterna(canais, c))}>×</button></span>)}
          {ufs.map((u) => <span key={u} className="pilula">UF {u}<button onClick={() => setUfs(alterna(ufs, u))}>×</button></span>)}
          <button className="botao" onClick={() => { setCanais([]); setUfs([]); }}>Limpar</button>
        </div>
      )}
      {erro && <div className="aviso erro" style={{ marginBottom: 20 }}>{erro}</div>}

      <div className={`grade ${carregando ? "carregando" : ""}`}>
        {/* KPIs: clicar troca a métrica do gráfico */}
        <Cartao classe="c3" expansivel={false} onClick={() => setMetrica("faturamento")} selecionado={metrica === "faturamento"}>
          <div className="cartao-cab"><span className="kpi-rotulo">Faturamento</span><span className="kpi-ico" style={{ background: "var(--rosa)" }}>$</span></div>
          <div className="kpi-valor">{moeda(k?.faturamento || 0)}</div><Delta a={k?.faturamento || 0} b={k?.faturamento_anterior || 0} />
        </Cartao>
        <Cartao classe="c3" expansivel={false} onClick={() => setMetrica("pedidos")} selecionado={metrica === "pedidos"}>
          <div className="cartao-cab"><span className="kpi-rotulo">Pedidos</span><span className="kpi-ico" style={{ background: "var(--laranja)" }}>#</span></div>
          <div className="kpi-valor">{numero(k?.pedidos || 0)}</div><Delta a={k?.pedidos || 0} b={k?.pedidos_anterior || 0} />
        </Cartao>
        <Cartao classe="c3" expansivel={false} onClick={() => setMetrica("ticket")} selecionado={metrica === "ticket"}>
          <div className="cartao-cab"><span className="kpi-rotulo">Ticket médio</span><span className="kpi-ico" style={{ background: "var(--verde)" }}>≈</span></div>
          <div className="kpi-valor">{moeda(ticket)}</div><Delta a={ticket} b={ticketAnt} />
        </Cartao>
        <Cartao classe="c3" expansivel={false}>
          <div style={{ display: "flex", alignItems: "center", gap: 16 }}>
            <Anel valor={margem} cor="var(--roxo)" />
            <div><div className="kpi-rotulo">Margem bruta</div><div style={{ fontWeight: 700, fontSize: 18, marginTop: 4 }}>{moedaCurta(fatCusto - (k?.custo || 0))}</div>
              <div className="cartao-sub">{numero(k?.unidades || 0)} unidades</div>
              {k && fatCusto < k.faturamento - 0.01 && <div className="cartao-sub">Só vendas do Bling (o histórico não tem custo)</div>}</div>
          </div>
        </Cartao>

        {/* Evolução diária */}
        <Cartao classe="c8" titulo={`${metrica === "faturamento" ? "Faturamento" : metrica === "pedidos" ? "Pedidos" : "Ticket médio"} por ${porMes ? "mês" : "dia"}`}
          sub={porMes ? "Clique numa barra para ver aquele mês" : "Clique numa barra para ver só aquele dia"}
          acoes={<Alternar<Metrica> valor={metrica} onChange={setMetrica} opcoes={[{ v: "faturamento", nome: "R$" }, { v: "pedidos", nome: "Pedidos" }, { v: "ticket", nome: "Ticket" }]} />}>
          <div style={{ height: 420 }}>
            {serie.length ? (
              <ResponsiveContainer>
                <BarChart data={serie}>
                  <defs><linearGradient id="gBar" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stopColor="#3AA7E3" /><stop offset="100%" stopColor="#2EC4A0" /></linearGradient></defs>
                  <CartesianGrid vertical={false} stroke="#E1E5EC" />
                  <XAxis dataKey="dia" tick={{ fontSize: 11, fill: "#8A94A6" }} axisLine={false} tickLine={false} />
                  <YAxis tick={{ fontSize: 11, fill: "#8A94A6" }} axisLine={false} tickLine={false} width={70}
                    tickFormatter={(v) => (metrica === "pedidos" ? numero(v) : moedaCurta(v))} />
                  <Tooltip cursor={{ fill: "rgba(58,167,227,.08)" }} content={<Dica fmt={fmtMetrica} />} />
                  <Bar dataKey="valor" fill="url(#gBar)" radius={[8, 8, 0, 0]} style={{ cursor: "pointer" }}
                    onClick={(d) => { const iso = (d as unknown as { payload?: { iso?: string } }).payload?.iso; if (iso) { setPreset("custom"); setPeriodo(porMes ? [iso, isoDia(new Date(Number(iso.slice(0, 4)), Number(iso.slice(5, 7)), 0))] : [iso, iso]); } }} />
                </BarChart>
              </ResponsiveContainer>
            ) : <div className="vazio">Sem vendas no período.</div>}
          </div>
        </Cartao>

        {/* Canais: clique filtra */}
        <Cartao classe="c4" titulo="Vendas por canal" sub="Clique para filtrar">
          <div style={{ height: 170 }}>
            <ResponsiveContainer>
              <PieChart>
                <Pie data={dados?.por_canal || []} dataKey="faturamento" nameKey="canal" innerRadius={48} outerRadius={78} paddingAngle={3}
                  onClick={(d) => setCanais(alterna(canais, (d as unknown as { canal: string }).canal))} style={{ cursor: "pointer" }}>
                  {(dados?.por_canal || []).map((c, i) => <Cell key={c.canal} fill={CORES[i % CORES.length]} stroke="none" />)}
                </Pie>
                <Tooltip formatter={(v) => moeda(Number(v))} />
              </PieChart>
            </ResponsiveContainer>
          </div>
          {(dados?.por_canal || []).map((c, i) => (
            <div key={c.canal} className={`barra-lista ${canais.includes(c.canal) ? "on" : ""}`} onClick={() => setCanais(alterna(canais, c.canal))}>
              <span style={{ fontSize: 13 }}><i style={{ display: "inline-block", width: 8, height: 8, borderRadius: 3, background: CORES[i % CORES.length], marginRight: 8 }} />{c.canal}</span>
              <span style={{ fontSize: 13, fontWeight: 500 }}>{moedaCurta(c.faturamento)} <span className="cartao-sub">{totalCanais ? ((c.faturamento / totalCanais) * 100).toFixed(0) : 0}%</span></span>
            </div>
          ))}
        </Cartao>

        {/* Produtos */}
        <Cartao classe="c7" titulo="Produtos mais vendidos" sub={`Top ${produtos.length} do período`}
          acoes={<Alternar valor={ordemProd} onChange={setOrdemProd} opcoes={[{ v: "faturamento", nome: "R$" }, { v: "unidades", nome: "Unidades" }]} />}>
          <div className="rolagem" style={{ maxHeight: 440 }}>
            {produtos.map((p, i) => (
              <div key={p.codigo} className="barra-lista" style={{ cursor: "default" }}>
                <span style={{ fontSize: 13, overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }} title={p.descricao}>
                  <span className="cartao-sub" style={{ marginRight: 8 }}>{p.codigo}</span>{p.descricao}</span>
                <span style={{ fontSize: 13, fontWeight: 500, whiteSpace: "nowrap" }}>
                  {ordemProd === "faturamento" ? moeda(p.faturamento) : `${numero(p.unidades)} un`}</span>
                <div className="barra-trilho"><span style={{ width: `${(Number(p[ordemProd]) / maxProd) * 100}%`, background: CORES[i % 5] }} /></div>
              </div>
            ))}
            {!produtos.length && <div className="vazio">Sem vendas no período.</div>}
          </div>
        </Cartao>

        {/* UF: clique filtra */}
        <Cartao classe="c5" titulo="Vendas por estado (UF)" sub="Clique para filtrar">
          <div className="rolagem" style={{ maxHeight: 440 }}>
            {(dados?.por_uf || []).map((u) => (
              <div key={u.uf} className={`barra-lista ${ufs.includes(u.uf) ? "on" : ""}`} onClick={() => setUfs(alterna(ufs, u.uf))}>
                <span style={{ fontSize: 13, fontWeight: 500 }}>{u.uf} <span className="cartao-sub">· {numero(u.pedidos)} pedidos</span></span>
                <span style={{ fontSize: 13 }}>{moeda(u.faturamento)}</span>
                <div className="barra-trilho"><span style={{ width: `${(u.faturamento / maxUf) * 100}%`, background: "linear-gradient(90deg,#F6A93B,#EC5B7E)" }} /></div>
              </div>
            ))}
          </div>
        </Cartao>

        {/* Pedidos */}
        <Cartao classe="c12" titulo="Pedidos do período" sub="Valor total do pedido = soma dos itens (valor + IPI + frete − desconto)" expansivel={false}
          acoes={pedidos ? <input className="campo" style={{ width: 240 }} placeholder="Buscar nº, cliente, canal…" value={busca} onChange={(e) => setBusca(e.target.value)} />
            : <button className="botao" onClick={verPedidos}>Ver pedidos</button>}>
          {pedidos && (
            <div className="rolagem">
              <table className="tabela">
                <thead><tr><th>Data</th><th>Nº</th><th>Canal</th><th>Cliente</th><th>UF</th><th className="num">Itens</th><th className="num">Valor</th></tr></thead>
                <tbody>{pedidosFiltrados.map((p) => (
                  <tr key={`${p.numero}-${p.serie}`}><td>{dataBR(p.data_emissao.slice(0, 10))}</td><td>{p.numero}{p.serie.startsWith("H") ? " (hist.)" : `/${p.serie}`}</td><td>{p.canal}</td>
                    <td>{p.cliente}</td><td>{p.uf}</td><td className="num">{numero(p.unidades)}</td><td className="num">{moeda(p.valor_total_pedido)}</td></tr>
                ))}</tbody>
              </table>
              {pedidos.length >= 2000 && <div className="cartao-sub" style={{ padding: 10 }}>Mostrando os 2.000 pedidos mais recentes. Reduza o período para ver todos.</div>}
            </div>
          )}
        </Cartao>
      </div>
    </>
  );
}
