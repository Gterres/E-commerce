"use client";
import { useEffect, useMemo, useState } from "react";
import { ResponsiveContainer, ComposedChart, Area, Line, XAxis, YAxis, Tooltip, CartesianGrid } from "recharts";
import { supabase } from "@/lib/supabase";
import { Titulo } from "@/components/Titulo";
import { Cartao, Alternar } from "@/components/Cartao";
import { moeda, numero, dataBR, isoDia } from "@/lib/format";
import { calcularPrecos, agruparPorPreco, serieDePrecos, contaPreco, type Venda, type VendaPreco } from "@/lib/precos";

type Produto = { codigo: string; descricao: string | null; unidades: number; ultima_venda: string };
type Periodo = "30" | "90" | "365" | "tudo";
type Ponto = ReturnType<typeof serieDePrecos>[number];
const PERIODOS: { v: Periodo; nome: string }[] = [
  { v: "30", nome: "30 dias" }, { v: "90", nome: "90 dias" }, { v: "365", nome: "12 meses" }, { v: "tudo", nome: "Tudo" },
];
const CAMPOS = "numero,serie,data_emissao,canal,uf,descricao,quantidade,valor_total,ipi,frete,desconto";
const LINHAS_INICIAIS = 200;
const un = (n: number) => `${numero(n)} ${Number(n) === 1 ? "unidade" : "unidades"}`;
const quandoBR = (q: string) => (q.length === 7 ? `${q.slice(5, 7)}/${q.slice(0, 4)}` : dataBR(q));

async function buscarVendas(codigo: string): Promise<Venda[]> {
  const todas: Venda[] = [];
  for (let de = 0; ; de += 1000) {
    const { data, error } = await supabase.from("vendas_itens").select(CAMPOS).eq("codigo", codigo)
      .order("data_emissao", { ascending: false }).order("numero").order("serie").range(de, de + 999);
    if (error) throw new Error(error.message);
    todas.push(...(data as Venda[]));
    if (data.length < 1000) return todas;
  }
}

const Dica = ({ active, payload }: { active?: boolean; payload?: { payload: Ponto }[] }) => {
  const p = payload?.[0]?.payload;
  if (!active || !p) return null;
  return (
    <div className="cartao" style={{ padding: "8px 12px", fontSize: 12 }}>
      <div className="cartao-sub">{quandoBR(p.quando)} · {un(p.unidades)}</div>
      <strong>Média {moeda(p.media)}</strong>
      <div>{p.faixa[0] === p.faixa[1] ? "Preço único" : `De ${moeda(p.faixa[0])} a ${moeda(p.faixa[1])}`}</div>
    </div>
  );
};

function Variacao({ v }: { v: number | null }) {
  if (v === null) return <span className="cartao-sub">—</span>;
  if (Math.abs(v) < 0.1) return <span className="cartao-sub">igual</span>;
  return <span className={`delta ${v > 0 ? "sobe" : "desce"}`}>{v > 0 ? "▲" : "▼"} {Math.abs(v).toFixed(1).replace(".", ",")}%</span>;
}

export default function Precos() {
  const [busca, setBusca] = useState("");
  const [resultados, setResultados] = useState<Produto[] | null>(null);
  const [produto, setProduto] = useState<Produto | null>(null);
  const [vendas, setVendas] = useState<VendaPreco[]>([]);
  const [carregando, setCarregando] = useState(false);
  const [erro, setErro] = useState<string | null>(null);
  const [periodo, setPeriodo] = useState<Periodo>("365");
  const [canal, setCanal] = useState("");
  const [precoSel, setPrecoSel] = useState<number | null>(null);
  const [verTodas, setVerTodas] = useState(false);

  // Procura enquanto a pessoa digita; respostas atrasadas de um texto antigo são ignoradas.
  useEffect(() => {
    const termo = busca.trim();
    if (termo.length < 2) { setResultados(null); return; }
    let vivo = true;
    const t = setTimeout(async () => {
      const { data, error } = await supabase.rpc("buscar_produtos", { p_termo: termo });
      if (!vivo) return;
      setErro(error ? error.message : null);
      setResultados(error ? null : (data as Produto[]));
    }, 250);
    return () => { vivo = false; clearTimeout(t); };
  }, [busca]);

  useEffect(() => {
    if (!produto) return;
    let vivo = true;
    setCarregando(true); setErro(null); setVendas([]); setCanal(""); setPrecoSel(null); setVerTodas(false);
    buscarVendas(produto.codigo)
      .then((v) => { if (vivo) setVendas(calcularPrecos(v)); })
      .catch((e: Error) => { if (vivo) setErro(e.message); })
      .finally(() => { if (vivo) setCarregando(false); });
    return () => { vivo = false; };
  }, [produto]);

  function escolher(p: Produto) { setProduto(p); setBusca(""); setResultados(null); }

  const noPeriodo = useMemo(() => {
    if (periodo === "tudo") return vendas;
    const inicio = new Date(); inicio.setDate(inicio.getDate() - Number(periodo) + 1);
    return vendas.filter((v) => v.data_emissao >= isoDia(inicio));
  }, [vendas, periodo]);
  const canais = useMemo(() => [...new Set(noPeriodo.map((v) => v.canal))].sort((a, b) => a.localeCompare(b, "pt-BR")), [noPeriodo]);
  // Um canal sem vendas no novo período deixa de filtrar, em vez de esvaziar a tela.
  const canalAtivo = canais.includes(canal) ? canal : "";
  const filtradas = useMemo(() => noPeriodo.filter((v) => !canalAtivo || v.canal === canalAtivo), [noPeriodo, canalAtivo]);

  const faixas = useMemo(() => agruparPorPreco(filtradas), [filtradas]);
  const totalUn = faixas.reduce((s, f) => s + f.unidades, 0);
  const mais = faixas[0];
  const minUn = faixas.length ? faixas[faixas.length - 1].unidades : 0;
  const empatados = faixas.filter((f) => f.unidades === minUn);
  const menos = empatados[0];
  const precos = faixas.map((f) => f.preco);
  const menor = Math.min(...precos), maior = Math.max(...precos);
  const ultima = filtradas.find(contaPreco);

  const porMes = periodo === "365" || periodo === "tudo";
  const serie = useMemo(() => serieDePrecos(filtradas, porMes), [filtradas, porMes]);
  const faixaSel = faixas.find((f) => f.preco === precoSel);
  const naTabela = filtradas.filter((v) => !faixaSel || faixaSel.precos.includes(v.preco));
  const simbolicas = filtradas.filter((v) => !contaPreco(v)).length;
  const alternarPreco = (p: number) => setPrecoSel(precoSel === p ? null : p);
  const mudarFiltro = (f: () => void) => { f(); setPrecoSel(null); setVerTodas(false); };

  return (
    <>
      <div className="topo">
        <Titulo leve="Histórico de" forte="Preços" sub="Preço por unidade pago pelo cliente: com IPI e desconto, sem frete" />
      </div>

      <div className="busca-produto">
        <input className="campo" autoFocus placeholder="Digite o SKU ou parte do nome do produto…" aria-label="Buscar SKU ou produto"
          value={busca} onChange={(e) => setBusca(e.target.value)}
          onKeyDown={(e) => { if (e.key === "Enter" && resultados?.length) escolher(resultados[0]); if (e.key === "Escape") setBusca(""); }} />
        {resultados && (
          <div className="busca-lista">
            {resultados.map((p) => (
              <button key={p.codigo} onClick={() => escolher(p)}>
                <b>{p.codigo}</b><span>{p.descricao}</span>
                <span className="cartao-sub">{un(p.unidades)} · última em {dataBR(p.ultima_venda)}</span>
              </button>
            ))}
            {!resultados.length && <div className="vazio" style={{ padding: 14 }}>Nenhuma venda encontrada para “{busca.trim()}”.</div>}
          </div>
        )}
      </div>
      {erro && <div className="aviso erro" style={{ marginBottom: 20 }}>{erro}</div>}
      {!produto && !erro && <div className="vazio">Busque um SKU para ver por quanto ele foi vendido.</div>}

      {produto && (
        <>
          <div className="topo" style={{ marginBottom: 20, alignItems: "center" }}>
            <div><div style={{ fontWeight: 700, fontSize: 18 }}>{produto.codigo}</div><div className="cartao-sub">{produto.descricao}</div></div>
            <div className="acoes" style={{ flexWrap: "wrap" }}>
              <select className="campo" style={{ width: 230 }} aria-label="Canal" value={canalAtivo} onChange={(e) => mudarFiltro(() => setCanal(e.target.value))}>
                <option value="">Todos os canais</option>
                {canais.map((c) => <option key={c}>{c}</option>)}
              </select>
              <Alternar<Periodo> valor={periodo} onChange={(p) => mudarFiltro(() => setPeriodo(p))} opcoes={PERIODOS} />
            </div>
          </div>

          {carregando && <div className="vazio">Carregando…</div>}
          {!carregando && !erro && !faixas.length && (
            <div className="vazio">Sem vendas com preço neste período.{" "}
              {periodo !== "tudo" && <button className="botao" onClick={() => mudarFiltro(() => setPeriodo("tudo"))}>Ver todo o histórico</button>}</div>
          )}

          {mais && ultima && (
            <div className="grade">
              <Cartao classe="c3" expansivel={false}>
                <div className="kpi-rotulo">Último preço</div>
                <div className="kpi-valor">{moeda(ultima.preco)}</div>
                <div className="cartao-sub">{dataBR(ultima.data_emissao)} · {ultima.canal}</div>
              </Cartao>
              <Cartao classe="c3" expansivel={false} onClick={() => alternarPreco(mais.preco)} selecionado={precoSel === mais.preco}>
                <div className="kpi-rotulo">Preço que mais vendeu</div>
                <div className="kpi-valor">{moeda(mais.preco)}</div>
                <div className="cartao-sub">{un(mais.unidades)} de {numero(totalUn)} ({numero((mais.unidades / totalUn) * 100)}%)</div>
              </Cartao>
              <Cartao classe="c3" expansivel={false} onClick={() => alternarPreco(menos.preco)} selecionado={precoSel === menos.preco && menos !== mais}>
                <div className="kpi-rotulo">Preço que menos vendeu</div>
                <div className="kpi-valor">{moeda(menos.preco)}</div>
                <div className="cartao-sub">{faixas.length === 1 ? "Só houve um preço no período"
                  : `${un(menos.unidades)}${empatados.length > 1 ? ` · o mais recente de ${numero(empatados.length)} preços empatados` : ""}`}</div>
              </Cartao>
              <Cartao classe="c3" expansivel={false}>
                <div className="kpi-rotulo">Variação do preço</div>
                <div className="kpi-valor">{numero(((maior - menor) / menor) * 100)}%</div>
                <div className="cartao-sub">Do menor, {moeda(menor)}, ao maior, {moeda(maior)}</div>
              </Cartao>

              <Cartao classe="c8" titulo={`Preço médio por ${porMes ? "mês" : "dia"}`} sub="Linha: preço médio. Faixa clara: do menor ao maior preço.">
                <div style={{ height: 340 }}>
                  <ResponsiveContainer>
                    <ComposedChart data={serie}>
                      <CartesianGrid vertical={false} stroke="#E1E5EC" />
                      <XAxis dataKey="quando" tickFormatter={(q: string) => (porMes ? quandoBR(q) : q.slice(8, 10) + "/" + q.slice(5, 7))}
                        tick={{ fontSize: 11, fill: "#8A94A6" }} axisLine={false} tickLine={false} minTickGap={24} />
                      <YAxis tick={{ fontSize: 11, fill: "#8A94A6" }} axisLine={false} tickLine={false} width={64}
                        domain={["auto", "auto"]} tickFormatter={(v: number) => `R$ ${numero(v)}`} />
                      <Tooltip content={<Dica />} />
                      <Area dataKey="faixa" type="linear" stroke="none" fill="#3AA7E3" fillOpacity={0.16} isAnimationActive={false} activeDot={false} />
                      <Line dataKey="media" type="linear" stroke="#3AA7E3" strokeWidth={2} isAnimationActive={false}
                        dot={serie.length <= 31 ? { r: 4, fill: "#3AA7E3", stroke: "#F1F3F7", strokeWidth: 2 } : false} activeDot={{ r: 5 }} />
                    </ComposedChart>
                  </ResponsiveContainer>
                </div>
              </Cartao>

              <Cartao classe="c4" titulo="Unidades por preço" sub={`${numero(faixas.length)} ${faixas.length === 1 ? "preço" : "preços"} · clique para filtrar as vendas`}>
                <div className="rolagem" style={{ maxHeight: 340 }}>
                  {faixas.map((f) => (
                    <div key={f.preco} className={`barra-lista ${precoSel === f.preco ? "on" : ""}`} onClick={() => alternarPreco(f.preco)}>
                      <span style={{ fontSize: 13, fontWeight: 500 }}>{moeda(f.preco)}</span>
                      <span style={{ fontSize: 13 }}>{numero(f.unidades)} un</span>
                      <div className="barra-trilho"><span style={{ width: `${(f.unidades / mais.unidades) * 100}%`, background: "var(--azul)" }} /></div>
                    </div>
                  ))}
                </div>
              </Cartao>

              <Cartao classe="c12" titulo="Últimas vendas" expansivel={false}
                sub={`${numero(naTabela.length)} ${naTabela.length === 1 ? "venda" : "vendas"} · variação contra a venda anterior no mesmo canal${simbolicas ? ` · ${numero(simbolicas)} com valor simbólico (abaixo de R$ 2) fora das contas` : ""}`}
                acoes={precoSel !== null && <span className="pilula">{moeda(precoSel)}<button aria-label="Tirar filtro de preço" onClick={() => setPrecoSel(null)}>×</button></span>}>
                <div className="rolagem">
                  <table className="tabela">
                    <thead><tr><th>Data</th><th>Nº</th><th>Canal</th><th>UF</th><th className="num">Qtd.</th><th className="num">Preço sem desconto</th>
                      <th className="num">Preço vendido</th><th className="num">Variação</th></tr></thead>
                    <tbody>{naTabela.slice(0, verTodas ? undefined : LINHAS_INICIAIS).map((v) => (
                      <tr key={`${v.numero}-${v.serie}`}>
                        <td>{dataBR(v.data_emissao)}</td><td>{v.numero}{v.serie.startsWith("H") ? " (hist.)" : `/${v.serie}`}</td><td>{v.canal}</td><td>{v.uf}</td>
                        <td className="num">{numero(v.quantidade)}</td><td className="num">{moeda(v.tabela)}</td>
                        <td className="num" style={{ fontWeight: 700 }}>{moeda(v.preco)}</td><td className="num"><Variacao v={v.variacao} /></td></tr>
                    ))}</tbody>
                  </table>
                  {!verTodas && naTabela.length > LINHAS_INICIAIS && (
                    <div className="vazio"><button className="botao" onClick={() => setVerTodas(true)}>Mostrar todas as {numero(naTabela.length)} vendas</button></div>
                  )}
                </div>
              </Cartao>
            </div>
          )}
        </>
      )}
    </>
  );
}
