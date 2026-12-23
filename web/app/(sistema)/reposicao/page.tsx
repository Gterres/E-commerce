"use client";
import { useEffect, useMemo, useState } from "react";
import { supabase } from "@/lib/supabase";
import { Titulo } from "@/components/Titulo";
import { Cartao } from "@/components/Cartao";
import { Anel } from "@/components/Anel";
import { numero, dataBR } from "@/lib/format";

type Linha = { codigo: string; produto: string; tipo_produto: string | null; saldo_bling: number; data_ultima_venda: string; necessario: number; saldo_microvix: number; transferir: number; status: string; data_referencia: string };
const STATUS = [
  { s: "Repor", cor: "var(--verde)", desc: "Microvix cobre a reposição completa" },
  { s: "Saldo insuficiente no Microvix", cor: "var(--laranja)", desc: "Não dá para completar até 3 (ignorado)" },
  { s: "Sem saldo no Microvix", cor: "var(--rosa)", desc: "Vendeu nos últimos 6 meses, sem estoque para repor" },
];
type Col = keyof Linha;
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
    const cab = ["Código", "Produto", "Tipo", "Saldo Bling", "Última venda", "Necessário", "Saldo Microvix", "Transferir", "Status"];
    const corpo = visiveis.map((l) => [l.codigo, l.produto, l.tipo_produto ?? "", l.saldo_bling, dataBR(l.data_ultima_venda), l.necessario, l.saldo_microvix, l.transferir, l.status]);
    const csv = [cab, ...corpo].map((r) => r.map((c) => `"${String(c).replace(/"/g, '""')}"`).join(";")).join("\r\n");
    baixar("\uFEFF" + csv, `reposicao_${linhas[0]?.data_referencia ?? "hoje"}.csv`, "text/csv");
  }
  const Th = ({ col, nome, num }: { col: Col; nome: string; num?: boolean }) => (
    <th className={num ? "num" : ""} onClick={() => setOrdem({ col, asc: ordem.col === col ? !ordem.asc : false })}>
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
            <button className="botao" onClick={exportar}>Exportar CSV</button>
            <button className="botao primario" onClick={exportarTxt} disabled={!paraTxt.length}>
              Exportar TXT ({selecionados.size ? "selecionados" : "todos"}: {numero(paraTxt.length)})</button></>}>
          <div className="rolagem" style={{ maxHeight: 620 }}>
            <table className="tabela">
              <thead><tr>
                <th className="marcar"><input type="checkbox" aria-label="Selecionar todos os SKUs da lista" checked={todosMarcados} disabled={!selecionaveis.length}
                  ref={(el) => { if (el) el.indeterminate = marcadosVisiveis > 0 && !todosMarcados; }}
                  onChange={(e) => marcar(selecionaveis.map((l) => l.codigo), e.target.checked)} /></th>
                <Th col="codigo" nome="Código" /><Th col="produto" nome="Produto" /><Th col="tipo_produto" nome="Tipo" />
                <Th col="saldo_bling" nome="Saldo Bling" num /><Th col="data_ultima_venda" nome="Última venda" />
                <Th col="saldo_microvix" nome="Saldo Microvix" num /><Th col="transferir" nome="Transferir" num /></tr></thead>
              <tbody>{visiveis.map((l) => (
                <tr key={l.codigo}>
                  <td className="marcar"><input type="checkbox" aria-label={`Selecionar SKU ${l.codigo}`} checked={selecionados.has(l.codigo)} disabled={!exportavel(l)}
                    title={exportavel(l) ? undefined : "Sem quantidade a transferir"} onChange={(e) => marcar([l.codigo], e.target.checked)} /></td>
                  <td>{l.codigo}</td><td>{l.produto}</td><td className="cartao-sub">{l.tipo_produto}</td>
                  <td className="num">{numero(l.saldo_bling)}</td><td>{dataBR(l.data_ultima_venda)}</td>
                  <td className="num">{numero(l.saldo_microvix)}</td><td className="num" style={{ fontWeight: 700 }}>{numero(l.transferir)}</td></tr>
              ))}</tbody>
            </table>
            {!carregando && !visiveis.length && <div className="vazio">Nada aqui. Envie as planilhas de estoque no Upload diário.</div>}
          </div>
        </Cartao>
      </div>
    </>
  );
}
