"use client";
import { Fragment, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { ResponsiveContainer, BarChart, Bar, XAxis, YAxis, Tooltip, CartesianGrid } from "recharts";
import { supabase } from "@/lib/supabase";
import { Titulo } from "@/components/Titulo";
import { Cartao, Alternar } from "@/components/Cartao";
import { SeletorProdutos } from "@/components/SeletorProdutos";
import { VendasDoProduto } from "@/components/VendasDoProduto";
import { useSessao } from "@/components/Sessao";
import type { ProdutoCampanha } from "@/lib/campanhas";
import { intervalo, type Preset } from "@/lib/periodo";
import { grupoDoPeriodo, serieVendas, totais, type PainelExcesso, type Ponto, type ProdutoExcesso } from "@/lib/excesso";
import { moeda, moedaCurta, numero, dataBR, isoDia } from "@/lib/format";

type Metrica = "faturamento" | "unidades";
type Col = "codigo" | "produto" | "onda" | "estoque" | "ultima_venda" | "unidades" | "medio" | "faturamento";
const COLUNAS: { id: Col; nome: string; num?: boolean; dica?: string }[] = [
  { id: "codigo", nome: "Código" }, { id: "produto", nome: "Produto" }, { id: "onda", nome: "Onda" },
  { id: "estoque", nome: "Estoque Microvix", num: true, dica: "Saldo na última planilha do Microvix enviada" },
  { id: "ultima_venda", nome: "Última venda", dica: "A mais recente de todo o histórico, mesmo fora do período" },
  { id: "unidades", nome: "Peças", num: true }, { id: "medio", nome: "Preço médio", num: true }, { id: "faturamento", nome: "Vendido", num: true },
];
const LINHAS_INICIAIS = 200;
const CORES_ONDA = ["var(--rosa)", "var(--laranja)", "var(--azul)", "var(--texto-suave)"];
const POR = { dia: "dia", semana: "semana", mes: "mês" };
const plural = (n: number) => `${numero(n)} ${n === 1 ? "produto" : "produtos"}`;
const medio = (p: ProdutoExcesso) => (Number(p.unidades) ? Number(p.faturamento) / Number(p.unidades) : 0);
const valorDe = (p: ProdutoExcesso, c: Col) => (c === "medio" ? medio(p) : p[c] ?? "");

const Dica = ({ active, payload }: { active?: boolean; payload?: { payload: Ponto }[] }) => {
  const p = payload?.[0]?.payload;
  if (!active || !p) return null;
  return (
    <div className="cartao" style={{ padding: "8px 12px", fontSize: 12 }}>
      <div className="cartao-sub">{p.nome}</div><strong>{moeda(p.faturamento)}</strong><div>{numero(p.unidades)} {p.unidades === 1 ? "peça" : "peças"}</div>
    </div>
  );
};

export default function Excesso() {
  const { podeEditar } = useSessao();
  const [preset, setPreset] = useState<Preset>("mes");
  const [[inicio, fim], setPeriodo] = useState<[string, string]>(() => intervalo("mes", new Date()));
  const [dados, setDados] = useState<PainelExcesso | null>(null);
  const [carregando, setCarregando] = useState(true);
  const [msg, setMsg] = useState<{ tipo: "ok" | "erro"; t: string } | null>(null);
  const [onda, setOnda] = useState<number | null>(null);
  const [metrica, setMetrica] = useState<Metrica>("faturamento");
  const [busca, setBusca] = useState("");
  const [verRetirados, setVerRetirados] = useState(false);
  const [ordem, setOrdem] = useState<{ col: Col; asc: boolean }>({ col: "faturamento", asc: false });
  const [verTodas, setVerTodas] = useState(false);
  const [aberto, setAberto] = useState<string | null>(null);
  const [marcados, setMarcados] = useState<Set<string>>(new Set());
  const [confirmar, setConfirmar] = useState(false);
  const [gravando, setGravando] = useState(false);
  const [novos, setNovos] = useState<ProdutoCampanha[] | null>(null);
  const [ondaNova, setOndaNova] = useState("");
  const pedido = useRef(0);

  const periodoValido = !!inicio && !!fim && inicio <= fim;
  // Só a resposta do último período pedido vale
  const carregar = useCallback(async () => {
    if (!periodoValido) return;
    const este = ++pedido.current;
    setCarregando(true);
    const { data, error } = await supabase.rpc("painel_excesso", { p_inicio: inicio, p_fim: fim });
    if (este !== pedido.current) return;
    if (error) setMsg({ tipo: "erro", t: "Não foi possível carregar os produtos em excesso. Atualize a página." });
    else setDados(data as PainelExcesso);
    setCarregando(false);
  }, [inicio, fim, periodoValido]);
  useEffect(() => { carregar(); }, [carregar]);

  function escolherPreset(p: Preset) {
    setPreset(p);
    if (p !== "custom") setPeriodo(intervalo(p, new Date()));
  }
  function limparSelecao() { setMarcados(new Set()); setConfirmar(false); }

  const ondas = useMemo(() => dados?.ondas || [], [dados]);
  const nomeOnda = (id: number) => ondas.find((o) => o.id === id)?.nome ?? "";
  const naLista = useMemo(() => (dados?.produtos || []).filter((p) => !p.retirado_em), [dados]);
  const retirados = useMemo(() => (dados?.produtos || []).filter((p) => p.retirado_em), [dados]);
  const daOnda = useMemo(() => naLista.filter((p) => !onda || p.onda === onda), [naLista, onda]);
  const t = totais(daOnda);

  const serie = useMemo(() => {
    if (!dados || !periodoValido) return { grupo: "dia" as const, pontos: [] };
    // Sem dias vazios no fim (vendas ainda não enviadas) nem antes da primeira venda do "Tudo"
    const ate = dados.ultima_venda && dados.ultima_venda < fim && dados.ultima_venda >= inicio ? dados.ultima_venda : fim;
    const de = preset === "tudo" && dados.por_dia[0] ? dados.por_dia[0].dia : inicio;
    const grupo = grupoDoPeriodo(de, ate);
    return { grupo, pontos: serieVendas(dados.por_dia.filter((v) => !onda || v.onda === onda), de, ate, grupo) };
  }, [dados, onda, inicio, fim, preset, periodoValido]);

  const visiveis = useMemo(() => {
    const termos = busca.toLowerCase().split(/\s+/).filter(Boolean);
    return (verRetirados ? retirados : naLista)
      .filter((p) => (!onda || p.onda === onda) && termos.every((w) => `${p.codigo} ${p.produto ?? ""}`.toLowerCase().includes(w)))
      .sort((a, b) => {
        const x = valorDe(a, ordem.col), y = valorDe(b, ordem.col);
        const r = typeof x === "number" && typeof y === "number" ? x - y : String(x).localeCompare(String(y), "pt-BR", { numeric: true });
        return ordem.asc ? r : -r;
      });
  }, [naLista, retirados, verRetirados, onda, busca, ordem]);
  // Uma ação só alcança o que está na lista mostrada, para nada escondido mudar sem querer
  const selecionados = visiveis.filter((p) => marcados.has(p.codigo));
  const todosMarcados = visiveis.length > 0 && selecionados.length === visiveis.length;

  async function gravar(linhas: { codigo: string; produto: string | null; onda: number; retirado_em: string | null }[], ok: string) {
    setGravando(true); setMsg(null);
    const { error } = await supabase.from("produtos_excesso").upsert(linhas);
    setGravando(false);
    if (error) { setMsg({ tipo: "erro", t: "Não foi possível salvar. Tente de novo." }); return false; }
    limparSelecao();
    setMsg({ tipo: "ok", t: ok });
    await carregar();
    return true;
  }
  const mudar = (mudanca: { onda?: number; retirado_em?: string | null }, ok: string) =>
    gravar(selecionados.map(({ codigo, produto, onda: o, retirado_em }) => ({ codigo, produto, onda: o, retirado_em, ...mudanca })), ok);
  async function adicionar(e: React.FormEvent) {
    e.preventDefault();
    if (!novos?.length || !ondaNova) return;
    const foi = await gravar(novos.map(({ codigo, produto }) => ({ codigo, produto, onda: Number(ondaNova), retirado_em: null })),
      `${plural(novos.length)} em ${nomeOnda(Number(ondaNova))}.`);
    if (foi) setNovos(null);
  }
  function marcar(codigos: string[], sim: boolean) {
    setConfirmar(false);
    setMarcados((atual) => { const s = new Set(atual); codigos.forEach((c) => (sim ? s.add(c) : s.delete(c))); return s; });
  }
  function exportar() {
    const num = (v: number) => String(Math.round(v * 100) / 100).replace(".", ",");
    const linhas = [COLUNAS.map((c) => c.nome), ...visiveis.map((p) => [p.codigo, p.produto ?? "", nomeOnda(p.onda), num(Number(p.estoque)),
      p.ultima_venda ? dataBR(p.ultima_venda) : "", num(Number(p.unidades)), num(medio(p)), num(Number(p.faturamento))])];
    const a = document.createElement("a");
    a.href = URL.createObjectURL(new Blob(["\uFEFF" + linhas.map((l) => l.map((c) => `"${c.replace(/"/g, '""')}"`).join(";")).join("\r\n")], { type: "text/csv;charset=utf-8" }));
    a.download = `excesso_${inicio}_a_${fim}.csv`; a.click();
  }

  return (
    <>
      <div className="topo">
        <Titulo leve="Produtos em" forte="Excesso" sub={dados?.ultima_venda
          ? `Vendas até ${dataBR(dados.ultima_venda)}, todos os canais${dados.data_estoque ? ` · Estoque Microvix de ${dataBR(dados.data_estoque)}` : ""}` : undefined} />
        <div style={{ display: "flex", flexDirection: "column", gap: 10, alignItems: "flex-end" }}>
          <Alternar<Preset> valor={preset} onChange={escolherPreset} opcoes={[
            { v: "7d", nome: "7 dias" }, { v: "30d", nome: "30 dias" }, { v: "mes", nome: "Mês atual" }, { v: "mes_ant", nome: "Mês anterior" },
            { v: "ano", nome: "Ano" }, { v: "tudo", nome: "Tudo" }, { v: "custom", nome: "Período" }]} />
          {preset === "custom" && (
            <div className="acoes">
              <input type="date" aria-label="De" className="campo" style={{ width: 160 }} value={inicio} onChange={(e) => setPeriodo([e.target.value, fim])} />
              <span className="cartao-sub">até</span>
              <input type="date" aria-label="Até" className="campo" style={{ width: 160 }} value={fim} onChange={(e) => setPeriodo([inicio, e.target.value])} />
            </div>
          )}
          {!periodoValido && <div role="alert" className="cartao-sub" style={{ color: "#C2364F" }}>Escolha as duas datas, com a primeira antes da segunda.</div>}
        </div>
      </div>
      {msg && <div role={msg.tipo === "erro" ? "alert" : "status"} className={`aviso ${msg.tipo}`} style={{ marginBottom: 20 }}>{msg.t}</div>}

      {!dados ? carregando && <div className="vazio">Carregando…</div> : (
        <div className={`grade ${carregando ? "carregando" : ""}`}>
          {ondas.map((o, i) => {
            const s = totais(naLista.filter((p) => p.onda === o.id));
            return (
              <Cartao key={o.id} classe="c3" expansivel={false} selecionado={onda === o.id} onClick={() => { setOnda(onda === o.id ? null : o.id); limparSelecao(); }}>
                <button className="onda-nome" aria-pressed={onda === o.id}><i style={{ background: CORES_ONDA[i % CORES_ONDA.length] }} />{o.nome}</button>
                <div className="cartao-sub">{o.faixa}</div>
                <div className="kpi-valor">{moeda(s.faturamento)}</div>
                <div className="cartao-sub">{numero(s.unidades)} peças · {numero(s.venderam)} de {plural(s.produtos)} com venda</div>
              </Cartao>
            );
          })}

          <Cartao classe="c12" titulo={`Vendido por ${POR[serie.grupo]}`} expansivel={false}
            sub={`${onda ? nomeOnda(onda) : "Todas as ondas"} · ${dataBR(inicio)} a ${dataBR(fim)}`}
            acoes={<Alternar<Metrica> valor={metrica} onChange={setMetrica} opcoes={[{ v: "faturamento", nome: "Valor" }, { v: "unidades", nome: "Peças" }]} />}>
            <div className="campanha-numeros" style={{ marginBottom: 20 }}>
              <div><div className="kpi-rotulo">Vendido</div><strong>{moeda(t.faturamento)}</strong></div>
              <div><div className="kpi-rotulo">Peças</div><strong>{numero(t.unidades)}</strong></div>
              <div><div className="kpi-rotulo">Preço médio</div><strong>{t.unidades ? moeda(t.medio) : "–"}</strong></div>
              <div><div className="kpi-rotulo">Produtos com venda</div><strong>{numero(t.venderam)} de {numero(t.produtos)}</strong></div>
            </div>
            <div style={{ height: 240 }}>
              <ResponsiveContainer>
                <BarChart data={serie.pontos}>
                  <CartesianGrid vertical={false} stroke="#E1E5EC" />
                  <XAxis dataKey="nome" tick={{ fontSize: 11, fill: "#8A94A6" }} axisLine={false} tickLine={false} minTickGap={12} />
                  <YAxis tick={{ fontSize: 11, fill: "#8A94A6" }} axisLine={false} tickLine={false} width={64} allowDecimals={false}
                    tickFormatter={(v: number) => (metrica === "faturamento" ? moedaCurta(v) : numero(v))} />
                  <Tooltip content={<Dica />} cursor={{ fill: "rgba(58,167,227,.08)" }} />
                  <Bar dataKey={metrica} fill="#3AA7E3" radius={[4, 4, 0, 0]} maxBarSize={36} isAnimationActive={false} />
                </BarChart>
              </ResponsiveContainer>
            </div>
          </Cartao>

          {novos && (
            <Cartao classe="c12" titulo="Adicionar produtos à lista" expansivel={false}>
              <form onSubmit={adicionar}>
                <SeletorProdutos escolhidos={novos} onChange={setNovos} funcao="buscar_produtos_excesso" rotulo="para adicionar" />
                <div className="acoes" style={{ marginTop: 16, flexWrap: "wrap" }}>
                  <select className="campo" style={{ width: 340 }} aria-label="Onda dos produtos novos" required value={ondaNova} onChange={(e) => setOndaNova(e.target.value)}>
                    <option value="" disabled>Escolha a onda</option>
                    {ondas.map((o) => <option key={o.id} value={o.id}>{o.nome} ({o.faixa})</option>)}</select>
                  <button className="botao primario" disabled={gravando || !novos.length || !ondaNova}>
                    {gravando ? "Salvando…" : `Adicionar${novos.length ? ` ${plural(novos.length)}` : ""}`}</button>
                  <button type="button" className="botao" onClick={() => setNovos(null)}>Cancelar</button>
                </div>
              </form>
            </Cartao>
          )}

          <Cartao classe="c12" expansivel={false} titulo={verRetirados ? "Produtos retirados" : onda ? nomeOnda(onda) : "Todos os produtos"}
            sub={`${plural(visiveis.length)} · clique em um produto para ver cada venda`}
            acoes={<><input className="campo" style={{ width: 230 }} placeholder="Buscar código, produto…" aria-label="Buscar na lista" value={busca} onChange={(e) => setBusca(e.target.value)} />
              {(retirados.length > 0 || verRetirados) && <button className={`botao ${verRetirados ? "ativo" : ""}`} aria-pressed={verRetirados}
                onClick={() => { setVerRetirados(!verRetirados); limparSelecao(); }}>Retirados ({numero(retirados.length)})</button>}
              <button className="botao" onClick={exportar} disabled={!visiveis.length}>Exportar CSV</button>
              {podeEditar && !novos && <button className="botao primario" onClick={() => { setMsg(null); setNovos([]); setOndaNova(onda ? String(onda) : ""); }}>Adicionar produtos</button>}</>}>
            {podeEditar && selecionados.length > 0 && (
              <div className="acoes" style={{ marginBottom: 14, flexWrap: "wrap" }}>
                <strong style={{ fontSize: 13 }}>{numero(selecionados.length)} {selecionados.length === 1 ? "selecionado" : "selecionados"}</strong>
                {confirmar ? <>
                  <span style={{ fontSize: 13 }}>Retirar da lista? As vendas {selecionados.length === 1 ? "dele" : "deles"} saem dos totais.</span>
                  <button className="botao" style={{ color: "#C2364F" }} disabled={gravando}
                    onClick={() => mudar({ retirado_em: new Date().toISOString() }, `${plural(selecionados.length)} fora da lista. Para desfazer, abra Retirados.`)}>Sim, retirar</button>
                  <button className="botao" onClick={() => setConfirmar(false)}>Não</button>
                </> : <>
                  <select className="campo" style={{ width: 190 }} aria-label="Mudar a onda dos selecionados" value="" disabled={gravando}
                    onChange={(e) => { const o = Number(e.target.value); mudar({ onda: o }, `${plural(selecionados.length)} em ${nomeOnda(o)}.`); }}>
                    <option value="" disabled>Mudar onda para…</option>
                    {ondas.map((o) => <option key={o.id} value={o.id}>{o.nome}</option>)}</select>
                  {verRetirados
                    ? <button className="botao" disabled={gravando} onClick={() => mudar({ retirado_em: null }, `${plural(selecionados.length)} de volta à lista.`)}>Voltar para a lista</button>
                    : <button className="botao" onClick={() => setConfirmar(true)}>Retirar da lista</button>}
                  <button className="botao" onClick={limparSelecao}>Limpar seleção</button>
                </>}
              </div>
            )}
            <div className="rolagem" style={{ maxHeight: 640 }}>
              <table className="tabela">
                <thead><tr>
                  {podeEditar && <th className="marcar"><input type="checkbox" aria-label="Selecionar todos os produtos mostrados" checked={todosMarcados} disabled={!visiveis.length}
                    ref={(el) => { if (el) el.indeterminate = selecionados.length > 0 && !todosMarcados; }}
                    onChange={(e) => marcar(visiveis.map((p) => p.codigo), e.target.checked)} /></th>}
                  {COLUNAS.map((c) => <th key={c.id} className={c.num ? "num" : ""} title={c.dica} onClick={() => setOrdem({ col: c.id, asc: ordem.col === c.id ? !ordem.asc : false })}>
                    {c.nome}{ordem.col === c.id ? (ordem.asc ? " ▲" : " ▼") : ""}</th>)}</tr></thead>
                <tbody>{visiveis.slice(0, verTodas ? undefined : LINHAS_INICIAIS).map((p) => (
                  <Fragment key={p.codigo}>
                    <tr style={{ cursor: "pointer" }} onClick={() => setAberto(aberto === p.codigo ? null : p.codigo)}>
                      {podeEditar && <td className="marcar" onClick={(e) => e.stopPropagation()}><input type="checkbox" aria-label={`Selecionar ${p.codigo}`}
                        checked={marcados.has(p.codigo)} onChange={(e) => marcar([p.codigo], e.target.checked)} /></td>}
                      <td><button className="abre-linha" aria-expanded={aberto === p.codigo}>{aberto === p.codigo ? "▾" : "▸"} {p.codigo}</button></td>
                      <td>{p.produto}</td><td style={{ whiteSpace: "nowrap" }}>{nomeOnda(p.onda)}</td><td className="num">{numero(p.estoque)}</td>
                      <td>{p.ultima_venda ? dataBR(p.ultima_venda) : <span className="cartao-sub">nunca vendeu</span>}</td>
                      <td className="num">{numero(p.unidades)}</td><td className="num">{Number(p.unidades) ? moeda(medio(p)) : "–"}</td>
                      <td className="num" style={{ fontWeight: 700 }}>{moeda(p.faturamento)}</td></tr>
                    {aberto === p.codigo && periodoValido && <tr><td colSpan={COLUNAS.length + (podeEditar ? 1 : 0)} style={{ padding: "8px 24px 20px" }}>
                      <VendasDoProduto codigo={p.codigo} inicio={inicio} fim={fim} /></td></tr>}
                  </Fragment>
                ))}</tbody>
              </table>
              {!verTodas && visiveis.length > LINHAS_INICIAIS && <div className="vazio"><button className="botao" onClick={() => setVerTodas(true)}>Mostrar todos os {plural(visiveis.length)}</button></div>}
              {!visiveis.length && <div className="vazio">{busca ? "Nenhum produto encontrado." : "Nenhum produto aqui."}</div>}
            </div>
          </Cartao>
        </div>
      )}
    </>
  );
}
