"use client";
import { useEffect, useState } from "react";
import { supabase } from "@/lib/supabase";
import type { ProdutoCampanha } from "@/lib/campanhas";
import { numero } from "@/lib/format";

/** Busca produtos por nome ou código e monta uma lista. `funcao` é a busca no banco. */
export function SeletorProdutos({ escolhidos, onChange, funcao = "buscar_produtos_campanha", rotulo = "na campanha" }: {
  escolhidos: ProdutoCampanha[]; onChange: (p: ProdutoCampanha[]) => void; funcao?: string; rotulo?: string;
}) {
  const [busca, setBusca] = useState("");
  const [achados, setAchados] = useState<{ total: number; itens: ProdutoCampanha[] } | null>(null);
  const [erro, setErro] = useState("");
  const codigos = new Set(escolhidos.map((p) => p.codigo));
  const faltam = (achados?.itens || []).filter((p) => !codigos.has(p.codigo));

  useEffect(() => {
    if (busca.trim().length < 2) { setAchados(null); setErro(""); return; }
    let vivo = true;
    const espera = setTimeout(async () => {
      const { data, error } = await supabase.rpc(funcao, { p_busca: busca });
      if (!vivo) return;
      setErro(error ? "Não foi possível buscar os produtos. Tente de novo." : "");
      setAchados(error ? null : data);
    }, 300);
    return () => { vivo = false; clearTimeout(espera); };
  }, [busca, funcao]);

  const alternar = (p: ProdutoCampanha) =>
    onChange(codigos.has(p.codigo) ? escolhidos.filter((x) => x.codigo !== p.codigo) : [...escolhidos, p]);
  const lista = (itens: ProdutoCampanha[]) => itens.map((p) => (
    <label key={p.codigo}><input type="checkbox" checked={codigos.has(p.codigo)} onChange={() => alternar(p)} />
      <span className="cartao-sub">{p.codigo}</span><span>{p.produto}</span></label>
  ));

  return (
    <div className="produtos">
      <div>
        <label className="rotulo" htmlFor="camp-busca">Buscar produtos por nome ou código</label>
        <div style={{ display: "flex", gap: 8 }}>
          <input id="camp-busca" className="campo" placeholder="Ex.: iphone 16" value={busca} autoComplete="off"
            onChange={(e) => setBusca(e.target.value)} onKeyDown={(e) => { if (e.key === "Enter") e.preventDefault(); }} />
          <button type="button" className="botao" style={{ whiteSpace: "nowrap" }} disabled={!faltam.length} onClick={() => onChange([...escolhidos, ...faltam])}>
            Adicionar todos{faltam.length ? ` (${numero(faltam.length)})` : ""}</button>
        </div>
        {erro && <div role="alert" className="aviso erro" style={{ marginTop: 10 }}>{erro}</div>}
        <div className="produtos-lista">
          {achados ? lista(achados.itens) : <div className="vazio">Digite para buscar e marque os produtos.</div>}
          {achados && !achados.total && <div className="vazio">Nenhum produto encontrado.</div>}
        </div>
        {achados && achados.total > achados.itens.length &&
          <div className="cartao-sub">Mostrando {numero(achados.itens.length)} de {numero(achados.total)}. Escreva mais para afinar a busca.</div>}
      </div>
      <div>
        <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", minHeight: 61 }}>
          <strong style={{ fontSize: 13 }}>{numero(escolhidos.length)} {rotulo}</strong>
          {escolhidos.length > 0 && <button type="button" className="botao" onClick={() => onChange([])}>Tirar todos</button>}
        </div>
        <div className="produtos-lista">
          {escolhidos.length ? lista(escolhidos) : <div className="vazio">Nenhum produto escolhido.</div>}
        </div>
      </div>
    </div>
  );
}
