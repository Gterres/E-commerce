"use client";
import { useEffect, useMemo, useState } from "react";
import { supabase } from "@/lib/supabase";
import { Titulo } from "@/components/Titulo";
import { Cartao } from "@/components/Cartao";
import { Anel } from "@/components/Anel";
import { SeletorColunas } from "@/components/SeletorColunas";
import { numero, dataBR } from "@/lib/format";

type Linha = { codigo: string; produto: string; tipo_produto: string | null; saldo_bling: number; data_ultima_venda: string; necessario: number; saldo_microvix: number; transferir: number; status: string; data_referencia: string; vendas_90d: number; vendas_30d: number };
const STATUS = [
  { s: "Repor", cor: "var(--verde)", desc: "Microvix cobre a reposição completa" },
  { s: "Saldo insuficiente no Microvix", cor: "var(--laranja)", desc: "Não dá para completar até 3 (ignorado)" },
  { s: "Sem saldo no Microvix", cor: "var(--rosa)", desc: "Vendeu nos últimos 6 meses, sem estoque para repor" },
];
type Col = keyof Linha;
type Coluna = { id: Col; nome: string; num?: boolean; fixa?: boolean; classe?: string; forte?: boolean; dica?: string; texto?: (l: Linha) => string };
const DICA_VENDAS = "Unidades vendidas até a data do estoque Bling, somando todos os canais";
const COLUNAS: Coluna[] = [
  { id: "codigo", nome: "Código", fixa: true },
  { id: "produto", nome: "Produto" },
  { id: "tipo_produto", nome: "Tipo", classe: "cartao-sub" },
  { id: "saldo_bling", nome: "Saldo Bling", num: true },
  { id: "data_ultima_venda", nome: "Última venda", texto: (l) => dataBR(l.data_ultima_venda) },
  { id: "vendas_90d", nome: "Vendas 90 dias", num: true, dica: DICA_VENDAS },
  { id: "vendas_30d", nome: "Vendas 30 dias", num: true, dica: DICA_VENDAS },
  { id: "necessario", nome: "Necessário", num: true },
  { id: "saldo_microvix", nome: "Saldo Microvix", num: true },
  { id: "transferir", nome: "Transferir", num: true, forte: true },
  { id: "status", nome: "Status" },
];
const OCULTAS_PADRAO: Col[] = ["necessario", "status"];
const CHAVE_COLUNAS = "reposicao.colunasOcultas";
const exportavel = (l: Linha) => Number(l.transferir) > 0;

function baixar(conteudo: string, nome: string, tipo: string) {
  const a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([conteudo], { type: `${tipo};charset=utf-8` }));
  a.download = nome; a.click();
}

export default function Reposicao() {
  const [linhas, setLinhas] = useState<Linha[]>([]);
  const [carregando, setCarregando] = useState(true);
  const [filtro, setFiltro] = useState("Repor");
  const [busca, setBusca] = useState("");
  const [ordem, setOrdem] = useState<{ col: Col; asc: boolean }>({ col: "data_ultima_venda", asc: false });
  const [selecionados, setSelecionados] = useState<Set<string>>(new Set());
  const [dataMvx, setDataMvx] = useState<string | null>(null);
  const [ocultas, setOcultas] = useState<Col[]>(OCULTAS_PADRAO);
  const colunas = COLUNAS.filter((c) => !ocultas.includes(c.id));

  // A escolha de colunas fica guardada neste navegador.
  useEffect(() => {
    try {
      const salvas = JSON.parse(localStorage.getItem(CHAVE_COLUNAS) ?? "null");
      if (Array.isArray(salvas)) setOcultas(COLUNAS.filter((c) => !c.fixa && salvas.includes(c.id)).map((c) => c.id));
    } catch { /* sem preferência válida: fica o padrão */ }
  }, []);
  function mudarColunas(novas: Col[]) {
    setOcultas(novas);
    try { localStorage.setItem(CHAVE_COLUNAS, JSON.stringify(novas)); } catch { /* navegador sem armazenamento */ }
  }

  useEffect(() => {
    (async () => {
      const todas: Linha[] = [];
      for (let de = 0; ; de += 1000) {
        const { data } = await supabase.from("v_reposicao").select("*").range(de, de + 999);
        todas.push(...((data as Linha[]) || []));
        if (!data || data.length < 1000) break;
      }
      const { data: m } = await supabase.from("estoque_microvix").select("data_referencia").order("data_referencia", { ascending: false }).limit(1);
      setDataMvx(m?.[0]?.data_referencia ?? null);
      setLinhas(todas); setCarregando(false);
    })();
  }, []);

  const contagem = useMemo(() => Object.fromEntries(STATUS.map(({ s }) => [s, linhas.filter((l) => l.status === s)])), [linhas]);
  const totalUn = (contagem["Repor"] || []).reduce((s, l) => s + Number(l.transferir), 0);
  const ordenadas = useMemo(() => [...linhas].sort((a, b) => {
    const x = a[ordem.col] ?? "", y = b[ordem.col] ?? "";
    const r = typeof x === "number" && typeof y === "number" ? x - y : String(x).localeCompare(String(y), "pt-BR", { numeric: true });
    return ordem.asc ? r : -r;
  }), [linhas, ordem]);
  const visiveis = useMemo(() => ordenadas.filter((l) => (!filtro || l.status === filtro) &&
    (!busca || `${l.codigo} ${l.produto} ${l.tipo_produto}`.toLowerCase().includes(busca.toLowerCase()))), [ordenadas, filtro, busca]);

  // A seleção vale mesmo quando a busca ou o filtro esconde a linha; sem seleção, o TXT leva a lista exibida.
  const selecionaveis = useMemo(() => visiveis.filter(exportavel), [visiveis]);
  const paraTxt = selecionados.size ? ordenadas.filter((l) => selecionados.has(l.codigo)) : selecionaveis;
  const marcadosVisiveis = selecionaveis.filter((l) => selecionados.has(l.codigo)).length;
  const todosMarcados = selecionaveis.length > 0 && marcadosVisiveis === selecionaveis.length;

  function marcar(codigos: string[], sim: boolean) {
    setSelecionados((atual) => {
      const novo = new Set(atual);
      codigos.forEach((c) => (sim ? novo.add(c) : novo.delete(c)));
      return novo;
    });
  }
  function exportarTxt() {
    baixar(paraTxt.map((l) => `${l.codigo};${Number(l.transferir)}`).join("\r\n"), `reposicao_${linhas[0]?.data_referencia ?? "hoje"}.txt`, "text/plain");
  }

  function exportar() {
    const cab = COLUNAS.map((c) => c.nome);
    const corpo = visiveis.map((l) => COLUNAS.map((c) => (c.texto ? c.texto(l) : l[c.id] ?? "")));
    const csv = [cab, ...corpo].map((r) => r.map((c) => `"${String(c).replace(/"/g, '""')}"`).join(";")).join("\r\n");
    baixar("\uFEFF" + csv, `reposicao_${linhas[0]?.data_referencia ?? "hoje"}.csv`, "text/csv");
  }
  const Th = ({ id: col, nome, num, dica }: Coluna) => (
    <th className={num ? "num" : ""} title={dica} onClick={() => setOrdem({ col, asc: ordem.col === col ? !ordem.asc : false })}>
      {nome}{ordem.col === col ? (ordem.asc ? " ▲" : " ▼") : ""}</th>
  );

  return (
    <>
      <div className="topo">
        <Titulo leve="Reposição de" forte="Estoque"
          sub={linhas[0] ? `Estoque Bling de ${dataBR(linhas[0].data_referencia)}${dataMvx ? ` · Microvix de ${dataBR(dataMvx)}` : ""} · máximo 3 por SKU · venda nos últimos 6 meses` : undefined} />
      </div>
      <div className={`grade ${carregando ? "carregando" : ""}`}>
        {STATUS.map(({ s, cor, desc }) => (
          <Cartao key={s} classe="c4" expansivel={false} onClick={() => setFiltro(filtro === s ? "" : s)} selecionado={filtro === s}>
            <div style={{ display: "flex", alignItems: "center", gap: 18 }}>
              <Anel valor={linhas.length ? ((contagem[s]?.length || 0) / linhas.length) * 100 : 0} cor={cor} texto={numero(contagem[s]?.length || 0)} />
              <div><div style={{ fontWeight: 700 }}>{s}</div><div className="cartao-sub">{desc}</div>
                {s === "Repor" && <div style={{ marginTop: 6, fontWeight: 700, color: "var(--verde)" }}>{numero(totalUn)} unidades a transferir</div>}</div>
            </div>
          </Cartao>
        ))}
        <Cartao classe="c12" titulo={filtro || "Todos os SKUs"} sub={`${numero(visiveis.length)} SKUs · ${selecionados.size ? `${numero(selecionados.size)} selecionados` : "clique no cabeçalho para ordenar"}`}
          acoes={<><input className="campo" style={{ width: 240 }} placeholder="Buscar código, produto…" value={busca} onChange={(e) => setBusca(e.target.value)} />
            {selecionados.size > 0 && <button className="botao" onClick={() => setSelecionados(new Set())}>Limpar seleção</button>}
            <SeletorColunas colunas={COLUNAS} ocultas={ocultas} onChange={mudarColunas} onPadrao={() => mudarColunas(OCULTAS_PADRAO)} />
            <button className="botao" onClick={exportar}>Exportar CSV</button>
            <button className="botao primario" onClick={exportarTxt} disabled={!paraTxt.length}>
              Exportar TXT ({selecionados.size ? "selecionados" : "todos"}: {numero(paraTxt.length)})</button></>}>
          <div className="rolagem" style={{ maxHeight: 620 }}>
            <table className="tabela">
              <thead><tr>
                <th className="marcar"><input type="checkbox" aria-label="Selecionar todos os SKUs da lista" checked={todosMarcados} disabled={!selecionaveis.length}
                  ref={(el) => { if (el) el.indeterminate = marcadosVisiveis > 0 && !todosMarcados; }}
                  onChange={(e) => marcar(selecionaveis.map((l) => l.codigo), e.target.checked)} /></th>
                {colunas.map((c) => <Th key={c.id} {...c} />)}</tr></thead>
              <tbody>{visiveis.map((l) => (
                <tr key={l.codigo}>
                  <td className="marcar"><input type="checkbox" aria-label={`Selecionar SKU ${l.codigo}`} checked={selecionados.has(l.codigo)} disabled={!exportavel(l)}
                    title={exportavel(l) ? undefined : "Sem quantidade a transferir"} onChange={(e) => marcar([l.codigo], e.target.checked)} /></td>
                  {colunas.map((c) => (
                    <td key={c.id} className={`${c.num ? "num" : ""} ${c.classe ?? ""}`} style={c.forte ? { fontWeight: 700 } : undefined}>
                      {c.texto ? c.texto(l) : c.num ? numero(l[c.id] as number) : l[c.id]}</td>
                  ))}</tr>
              ))}</tbody>
            </table>
            {!carregando && !visiveis.length && <div className="vazio">Nada aqui. Envie as planilhas de estoque no Upload diário.</div>}
          </div>
        </Cartao>
      </div>
    </>
  );
}
