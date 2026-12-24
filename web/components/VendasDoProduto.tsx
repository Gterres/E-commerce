"use client";
import { useEffect, useState } from "react";
import { supabase } from "@/lib/supabase";
import { moeda, numero, dataBR } from "@/lib/format";

type Venda = { numero: number; serie: string; data_emissao: string; canal: string; uf: string | null; quantidade: number; total: number };

/** Cada venda de um SKU no período, da mais recente para a mais antiga. Sem `canais`, mostra todos. */
export function VendasDoProduto({ codigo, inicio, fim, canais }: { codigo: string; inicio: string; fim: string; canais?: string[] | null }) {
  const [vendas, setVendas] = useState<Venda[] | null>(null);
  const [erro, setErro] = useState(false);

  const chaveCanais = canais ? JSON.stringify(canais) : "";
  useEffect(() => {
    let vivo = true;
    setVendas(null); setErro(false);
    let consulta = supabase.from("vendas_itens").select("numero,serie,data_emissao,canal,uf,quantidade,total").eq("codigo", codigo)
      .gte("data_emissao", inicio).lte("data_emissao", `${fim} 23:59:59.999`);
    if (chaveCanais) consulta = consulta.in("canal", JSON.parse(chaveCanais));
    consulta.order("data_emissao", { ascending: false }).order("numero", { ascending: false }).limit(1000)
      .then(({ data, error }) => { if (!vivo) return; setErro(!!error); setVendas((data as Venda[]) || []); });
    return () => { vivo = false; };
  }, [codigo, inicio, fim, chaveCanais]);

  if (erro) return <div role="alert" className="aviso erro">Não foi possível carregar as vendas. Tente de novo.</div>;
  if (!vendas) return <div className="vazio">Carregando…</div>;
  if (!vendas.length) return <div className="vazio">Nenhuma venda deste produto no período.</div>;
  return (
    <div className="rolagem" style={{ maxHeight: 320 }}>
      <table className="tabela">
        <thead><tr><th>Data</th><th>Nº</th><th>Canal</th><th>UF</th><th className="num">Peças</th><th className="num">Vendido</th></tr></thead>
        <tbody>{vendas.map((v) => (
          <tr key={`${v.numero}-${v.serie}`}><td>{dataBR(v.data_emissao)}</td><td>{v.numero}{v.serie.startsWith("H") ? " (hist.)" : `/${v.serie}`}</td>
            <td>{v.canal}</td><td>{v.uf}</td><td className="num">{numero(v.quantidade)}</td><td className="num">{moeda(v.total)}</td></tr>))}</tbody>
      </table>
      {vendas.length === 1000 && <div className="cartao-sub" style={{ padding: 10 }}>Mostrando as 1.000 vendas mais recentes.</div>}
    </div>
  );
}
