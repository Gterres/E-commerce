"use client";
import { useEffect, useState } from "react";
import { supabase } from "@/lib/supabase";
import { SITUACOES, situacao, periodo, type Campanha, type Detalhe } from "@/lib/campanhas";
import { moeda, numero, dataBR } from "@/lib/format";

export function CartaoCampanha({ c, podeEditar, onEditar, onExcluir }: {
  c: Campanha; podeEditar: boolean; onEditar: () => void; onExcluir: () => void;
}) {
  const [aberto, setAberto] = useState(false);
  const [confirmar, setConfirmar] = useState(false);
  const [detalhe, setDetalhe] = useState<Detalhe | null>(null);
  const [erro, setErro] = useState("");
  const [aba, setAba] = useState<"produtos" | "pedidos">("produtos");
  const s = SITUACOES[situacao(c)];

  // c muda de referência a cada recarga: o detalhe aberto acompanha uma edição
  useEffect(() => {
    if (!aberto) return;
    let vivo = true;
    supabase.rpc("campanha_detalhe", { p_id: c.id }).then(({ data, error }) => {
      if (!vivo) return;
      setErro(error ? "Não foi possível abrir os detalhes. Tente de novo." : "");
      if (!error) setDetalhe(data as Detalhe);
    });
    return () => { vivo = false; };
  }, [aberto, c]);

  return (
    <section className={`cartao ${aberto ? "c12" : "c6"}`} aria-label={c.nome}>
      <div className="cartao-cab" style={{ alignItems: "flex-start" }}>
        <div><div className="cartao-titulo" style={{ fontSize: 16 }}>{c.nome}</div>
          <div className="cartao-sub" style={{ marginTop: 4 }}>{periodo(c)}</div></div>
        <span className="pilula" style={{ color: s.cor, fontWeight: 700 }}>{s.nome}</span>
      </div>
      {c.descricao && <p style={{ fontSize: 13, margin: "0 0 16px", whiteSpace: "pre-line" }}>{c.descricao}</p>}
      <div className="campanha-numeros">
        <div><div className="kpi-rotulo">Vendido</div><strong>{moeda(c.faturamento)}</strong></div>
        <div><div className="kpi-rotulo">Ticket médio</div><strong>{c.pedidos ? moeda(c.faturamento / c.pedidos) : "–"}</strong></div>
        <div><div className="kpi-rotulo">Pedidos</div><strong>{numero(c.pedidos)}</strong></div>
        <div><div className="kpi-rotulo">Peças</div><strong>{numero(c.unidades)}</strong>
          {c.gratis > 0 && <div className="cartao-sub">{numero(c.gratis)} grátis</div>}</div>
      </div>
      <div className="cartao-sub" style={{ margin: "14px 0" }}>
        {c.todos_produtos ? "Todos os produtos do canal" : `${numero(c.produtos)} ${c.produtos === 1 ? "produto" : "produtos"}`}
        {c.min_pecas > 1 && ` · conta pedidos com ${c.min_pecas} ou mais peças da campanha`}
      </div>
      <div className="acoes" style={{ flexWrap: "wrap" }}>
        <button className={`botao ${aberto ? "ativo" : ""}`} aria-expanded={aberto} onClick={() => setAberto(!aberto)}>{aberto ? "Fechar detalhes" : "Ver produtos e pedidos"}</button>
        {podeEditar && !confirmar && <><button className="botao" onClick={onEditar}>Editar</button>
          <button className="botao" onClick={() => setConfirmar(true)}>Excluir</button></>}
        {confirmar && <><span style={{ fontSize: 13 }}>Excluir esta campanha?</span>
          <button className="botao" style={{ color: "#C2364F" }} onClick={onExcluir}>Sim, excluir</button>
          <button className="botao" onClick={() => setConfirmar(false)}>Não</button></>}
      </div>
      {aberto && (
        <div style={{ marginTop: 20 }}>
          <div className="acoes" style={{ marginBottom: 12 }}>
            <button className={`botao ${aba === "produtos" ? "ativo" : ""}`} onClick={() => setAba("produtos")}>Produtos</button>
            <button className={`botao ${aba === "pedidos" ? "ativo" : ""}`} onClick={() => setAba("pedidos")}>Pedidos</button>
          </div>
          {erro ? <div role="alert" className="aviso erro">{erro}</div> : !detalhe ? <div className="vazio">Carregando…</div> : (
            <div className="rolagem">
              {aba === "produtos" ? (
                <table className="tabela">
                  <thead><tr><th>Código</th><th>Produto</th><th className="num">Peças</th><th className="num">Vendido</th></tr></thead>
                  <tbody>{detalhe.produtos.map((p) => (
                    <tr key={p.codigo}><td>{p.codigo}</td><td>{p.produto}</td><td className="num">{numero(p.unidades)}</td><td className="num">{moeda(p.faturamento)}</td></tr>))}</tbody>
                </table>
              ) : (
                <table className="tabela">
                  <thead><tr><th>Data</th><th>Nº</th><th>Canal</th><th>Cliente</th><th>UF</th><th className="num">Peças</th><th className="num">Vendido</th></tr></thead>
                  <tbody>{detalhe.pedidos.map((p) => (
                    <tr key={`${p.numero}-${p.serie}`}><td>{dataBR(p.data)}</td><td>{p.numero}{p.serie.startsWith("H") ? " (hist.)" : `/${p.serie}`}</td><td>{p.canal}</td>
                      <td>{p.cliente}</td><td>{p.uf}</td><td className="num">{numero(p.unidades)}</td><td className="num">{moeda(p.valor)}</td></tr>))}</tbody>
                </table>
              )}
              {!detalhe[aba].length && <div className="vazio">Nenhuma venda nesta campanha até agora.</div>}
              {aba === "pedidos" && detalhe.pedidos.length < c.pedidos && <div className="cartao-sub" style={{ padding: 10 }}>Mostrando os {numero(detalhe.pedidos.length)} pedidos mais recentes.</div>}
            </div>
          )}
        </div>
      )}
    </section>
  );
}
