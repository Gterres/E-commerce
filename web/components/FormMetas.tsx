"use client";
import { useState } from "react";
import { supabase } from "@/lib/supabase";
import { moeda } from "@/lib/format";
import { lerValor, mesCurto, somaMeses, type PainelMetas } from "@/lib/metas";

const texto = (v: number | null) => (v === null ? "" : v.toLocaleString("pt-BR", { maximumFractionDigits: 2 }));

export function FormMetas({ dados, aoSalvar, aoCancelar }: { dados: PainelMetas; aoSalvar: () => void; aoCancelar: () => void }) {
  const [valores, setValores] = useState<Record<string, string>>(() => Object.fromEntries(dados.canais.map((c) => [c.canal, texto(c.meta)])));
  const [ocupado, setOcupado] = useState(false);
  const [erro, setErro] = useState("");
  const total = Object.values(valores).reduce((s, v) => s + (lerValor(v) || 0), 0);

  async function salvar(e: React.FormEvent) {
    e.preventDefault(); setErro("");
    const metas = dados.canais.map((c) => ({ canal: c.canal, valor: lerValor(valores[c.canal]) }));
    const ruim = metas.find((m) => m.valor !== null && !(m.valor > 0));
    if (ruim) { setErro(`Confira a meta de ${ruim.canal}: use um valor maior que zero, como 150.000 ou 150.000,50.`); return; }
    setOcupado(true);
    const { error } = await supabase.rpc("salvar_metas_canais", { p_mes: dados.mes, p_metas: metas });
    setOcupado(false);
    if (error) setErro(`Não foi possível salvar as metas. ${error.message}`); else aoSalvar();
  }

  return (
    <form onSubmit={salvar}>
      <div className="campos">
        {dados.canais.map((c, i) => (
          <div key={c.canal}>
            <label className="rotulo" htmlFor={`meta-${i}`}>{c.canal} (R$)</label>
            <input id={`meta-${i}`} className="campo" inputMode="decimal" autoComplete="off" placeholder="Sem meta" aria-describedby={`meta-${i}-ref`}
              value={valores[c.canal]} onChange={(e) => { setErro(""); setValores({ ...valores, [c.canal]: e.target.value }); }} />
            <div id={`meta-${i}-ref`} className="cartao-sub" style={{ marginTop: 6 }}>
              Vendeu {moeda(c.mes_anterior)} em {mesCurto(somaMeses(dados.mes, -1))} e {moeda(c.ano_anterior)} em {mesCurto(somaMeses(dados.mes, -12))}</div>
          </div>
        ))}
      </div>
      {erro && <div role="alert" className="aviso erro" style={{ marginTop: 16 }}>{erro}</div>}
      <div className="acoes" style={{ marginTop: 18, flexWrap: "wrap" }}>
        <button className="botao primario" disabled={ocupado}>{ocupado ? "Salvando…" : "Salvar metas"}</button>
        <button type="button" className="botao" onClick={aoCancelar}>Cancelar</button>
        <span className="cartao-sub">Soma das metas: <strong>{moeda(total)}</strong></span>
      </div>
    </form>
  );
}
