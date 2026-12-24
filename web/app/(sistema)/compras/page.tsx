"use client";
import { useEffect, useMemo, useState } from "react";
import Link from "next/link";
import { supabase } from "@/lib/supabase";
import { Titulo } from "@/components/Titulo";
import { Cartao, Alternar } from "@/components/Cartao";
import { alertaDe, quantidadeComprar, type Alerta, type ProdutoCompra } from "@/lib/compras";
import { numero, dataBR } from "@/lib/format";

type Linha = ProdutoCompra & { comprar: number; alerta: Alerta | null };
type Dias = "30" | "60" | "90";
type Quais = "campeoes" | "todos";
type Col = "codigo" | "produto" | "saldo_bling" | "saldo_microvix" | "vendas_90d" | "vendas_30d" | "ultima_venda" | "comprar";

const ALERTAS: { id: Alerta; nome: string; cor: string; desc: string }[] = [
  { id: "comprar", nome: "Sem estoque nenhum", cor: "var(--rosa)", desc: "Zerados no Bling e sem saldo no Microvix" },
  { id: "acabando", nome: "Acabando", cor: "var(--laranja)", desc: "Têm saldo, mas não cobrem os dias escolhidos" },
  { id: "transferir", nome: "Repor do Microvix", cor: "var(--verde)", desc: "Zerados no Bling, com saldo no Microvix" },
  { id: "fora", nome: "Fora da planilha do Bling", cor: "var(--roxo)", desc: "Vendem e têm saldo no Microvix, mas não vieram no estoque Bling" },
];
const DICA_VENDAS = "Unidades vendidas até a data do estoque Bling, somando todos os canais";
const COLUNAS: { id: Col; nome: string; num?: boolean; dica?: string }[] = [
  { id: "codigo", nome: "Código" }, { id: "produto", nome: "Produto" },
  { id: "saldo_bling", nome: "Saldo Bling", num: true, dica: "– quer dizer que o SKU não veio na planilha do Bling" },
  { id: "saldo_microvix", nome: "Saldo Microvix", num: true },
  { id: "vendas_90d", nome: "Vendas 90 dias", num: true, dica: DICA_VENDAS }, { id: "vendas_30d", nome: "Vendas 30 dias", num: true, dica: DICA_VENDAS },
  { id: "ultima_venda", nome: "Última venda" },
  { id: "comprar", nome: "Comprar", num: true, dica: "Venda média dos últimos 90 dias × dias escolhidos, menos o saldo do Bling e do Microvix" },
];
const plural = (n: number, um: string, varios: string) => `${numero(n)} ${n === 1 ? um : varios}`;

export default function Compras() {
  const [produtos, setProdutos] = useState<ProdutoCompra[]>([]);
  const [estado, setEstado] = useState<"carregando" | "ok" | "erro">("carregando");
  const [dias, setDias] = useState<Dias>("30");
  const [quais, setQuais] = useState<Quais>("campeoes");
  const [alerta, setAlerta] = useState<Alerta | null>(null);
  const [busca, setBusca] = useState("");
  const [ordem, setOrdem] = useState<{ col: Col; asc: boolean }>({ col: "comprar", asc: false });
  const [marcados, setMarcados] = useState<Set<string>>(new Set());

  useEffect(() => {
    (async () => {
      const todos: ProdutoCompra[] = [];
      for (let de = 0; ; de += 1000) {
        const { data, error } = await supabase.from("v_lista_compra").select("*").order("codigo").range(de, de + 999);
        if (error) { setEstado("erro"); return; }
        todos.push(...(data as ProdutoCompra[]));
        if (data.length < 1000) break;
      }
      setProdutos(todos); setEstado("ok");
    })();
  }, []);

  const linhas = useMemo<Linha[]>(() => produtos.filter((p) => quais === "todos" || p.campeao)
    .map((p) => ({ ...p, comprar: quantidadeComprar(p, Number(dias)), alerta: alertaDe(p, Number(dias)) })), [produtos, quais, dias]);
  // Sem alerta escolhido, a tabela é a lista de compra
  const visiveis = useMemo(() => {
    const termos = busca.toLowerCase().split(/\s+/).filter(Boolean);
    return linhas
      .filter((l) => (alerta ? l.alerta === alerta : l.comprar > 0) && termos.every((t) => `${l.codigo} ${l.produto}`.toLowerCase().includes(t)))
      .sort((a, b) => {
        const x = a[ordem.col] ?? 0, y = b[ordem.col] ?? 0;
        const r = typeof x === "number" && typeof y === "number" ? x - y : String(x).localeCompare(String(y), "pt-BR", { numeric: true });
        return (ordem.asc ? r : -r) || Number(b.vendas_90d) - Number(a.vendas_90d);
      });
  }, [linhas, alerta, busca, ordem]);
  // Só vai para o arquivo o que está na lista mostrada
  const compraveis = visiveis.filter((l) => l.comprar > 0);
  const selecionados = compraveis.filter((l) => marcados.has(l.codigo));
  const paraExportar = selecionados.length ? selecionados : compraveis;
  const todosMarcados = compraveis.length > 0 && selecionados.length === compraveis.length;
  const pecas = paraExportar.reduce((s, l) => s + l.comprar, 0);

  const { data_bling: dataBling, data_microvix: dataMicrovix } = produtos[0] ?? {};

  function marcar(codigos: string[], sim: boolean) {
    setMarcados((atual) => { const s = new Set(atual); codigos.forEach((c) => (sim ? s.add(c) : s.delete(c))); return s; });
  }
  function exportar() {
    const corpo = paraExportar.map((l) => [l.codigo, l.produto, l.comprar, l.saldo_bling ?? "", l.saldo_microvix, l.vendas_90d, l.vendas_30d, dataBR(l.ultima_venda)]);
    const csv = [["Código", "Produto", "Comprar", "Saldo Bling", "Saldo Microvix", "Vendas 90 dias", "Vendas 30 dias", "Última venda"], ...corpo]
      .map((r) => r.map((c) => `"${String(c).replace(/"/g, '""')}"`).join(";")).join("\r\n");
    const a = document.createElement("a");
    a.href = URL.createObjectURL(new Blob(["\uFEFF" + csv], { type: "text/csv;charset=utf-8" }));
    a.download = `lista_de_compra_${dataBling ?? "hoje"}.csv`; a.click();
  }

  return (
    <>
      <div className="topo">
        <Titulo leve="Lista de" forte="Compra"
          sub={dataBling ? `Estoque Bling de ${dataBR(dataBling)}${dataMicrovix ? ` · Microvix de ${dataBR(dataMicrovix)}` : ""} · vendas de 90 dias` : undefined} />
        <div className="acoes" style={{ flexWrap: "wrap", gap: 20 }}>
          <Alternar<Quais> valor={quais} onChange={setQuais} opcoes={[{ v: "campeoes", nome: "Campeões de venda" }, { v: "todos", nome: "Todos que venderam" }]} />
          <div className="acoes" style={{ flexWrap: "wrap" }}><span className="cartao-sub">Comprar para</span>
            <Alternar<Dias> valor={dias} onChange={setDias} opcoes={[{ v: "30", nome: "30 dias" }, { v: "60", nome: "60 dias" }, { v: "90", nome: "90 dias" }]} /></div>
        </div>
      </div>
      {estado === "erro" && <div role="alert" className="aviso erro">Não foi possível carregar a lista de compra. Atualize a página.</div>}
      {estado === "ok" && dataBling && dataMicrovix !== dataBling && (
        <div role="alert" className="aviso erro" style={{ marginBottom: 20 }}>
          {dataMicrovix ? `O estoque do Microvix é de ${dataBR(dataMicrovix)} e o do Bling é de ${dataBR(dataBling)}. ` : "Falta a planilha de estoque do Microvix. "}
          Envie as duas do mesmo dia no Upload diário antes de comprar.</div>
      )}

      {estado !== "erro" && (
        <div className={`grade ${estado === "carregando" ? "carregando" : ""}`}>
          {ALERTAS.map((a) => (
            <Cartao key={a.id} classe="c3" expansivel={false} selecionado={alerta === a.id} onClick={() => setAlerta(alerta === a.id ? null : a.id)}>
              <button className="onda-nome" aria-pressed={alerta === a.id}><i style={{ background: a.cor }} />{a.nome}</button>
              <div className="kpi-valor">{numero(linhas.filter((l) => l.alerta === a.id).length)}</div>
              <div className="cartao-sub">{a.desc}</div>
            </Cartao>
          ))}

          <Cartao classe="c12" expansivel={false} titulo={ALERTAS.find((a) => a.id === alerta)?.nome ?? "O que comprar"}
            sub={<>{plural(visiveis.length, "produto", "produtos")}
              {compraveis.length > 0 && ` · ${plural(pecas, "peça", "peças")} a comprar${selecionados.length ? ` em ${plural(selecionados.length, "selecionado", "selecionados")}` : ""}`}
              {alerta === "transferir" && <> · <Link href="/reposicao" style={{ color: "var(--azul)" }}>abrir a Reposição</Link></>}</>}
            acoes={<><input className="campo" style={{ width: 230 }} placeholder="Buscar código, produto…" aria-label="Buscar na lista" value={busca} onChange={(e) => setBusca(e.target.value)} />
              {selecionados.length > 0 && <button className="botao" onClick={() => setMarcados(new Set())}>Limpar seleção</button>}
              <button className="botao primario" onClick={exportar} disabled={!paraExportar.length}>
                Exportar CSV ({selecionados.length ? "selecionados" : "todos"}: {numero(paraExportar.length)})</button></>}>
            <div className="rolagem" style={{ maxHeight: 640 }}>
              <table className="tabela">
                <thead><tr>
                  <th className="marcar"><input type="checkbox" aria-label="Selecionar todos os produtos da lista" checked={todosMarcados} disabled={!compraveis.length}
                    ref={(el) => { if (el) el.indeterminate = selecionados.length > 0 && !todosMarcados; }}
                    onChange={(e) => marcar(compraveis.map((l) => l.codigo), e.target.checked)} /></th>
                  {COLUNAS.map((c) => <th key={c.id} className={c.num ? "num" : ""} title={c.dica} onClick={() => setOrdem({ col: c.id, asc: ordem.col === c.id ? !ordem.asc : false })}>
                    {c.nome}{ordem.col === c.id ? (ordem.asc ? " ▲" : " ▼") : ""}</th>)}</tr></thead>
                <tbody>{visiveis.map((l) => (
                  <tr key={l.codigo}>
                    <td className="marcar"><input type="checkbox" aria-label={`Selecionar ${l.codigo}`} checked={marcados.has(l.codigo)} disabled={!l.comprar}
                      title={l.comprar ? undefined : "Nada a comprar"} onChange={(e) => marcar([l.codigo], e.target.checked)} /></td>
                    <td>{l.codigo}</td><td>{l.produto}</td>
                    <td className="num">{l.saldo_bling === null ? "–" : numero(l.saldo_bling)}</td><td className="num">{numero(l.saldo_microvix)}</td>
                    <td className="num">{numero(l.vendas_90d)}</td><td className="num">{numero(l.vendas_30d)}</td><td>{dataBR(l.ultima_venda)}</td>
                    <td className="num" style={{ fontWeight: 700 }}>{numero(l.comprar)}</td></tr>
                ))}</tbody>
              </table>
              {estado === "ok" && !visiveis.length && <div className="vazio">{!produtos.length ? "Envie as planilhas de vendas e estoque no Upload diário." : busca ? "Nenhum produto encontrado." : "Nenhum produto aqui."}</div>}
            </div>
            <p className="cartao-sub" style={{ margin: "14px 0 0" }}>
              Campeões são os produtos que somam 80% do faturamento de 90 dias, fora FULL e Amazon FBA. A quantidade a comprar usa a venda média de todos os canais e
              desconta o saldo do Bling e do Microvix; o estoque que já está no FULL e na Amazon não entra na conta.</p>
          </Cartao>
        </div>
      )}
    </>
  );
}
