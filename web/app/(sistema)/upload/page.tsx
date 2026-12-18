"use client";
import { useEffect, useRef, useState } from "react";
import { supabase } from "@/lib/supabase";
import { Titulo } from "@/components/Titulo";
import { Cartao } from "@/components/Cartao";
import { useSessao } from "@/components/Sessao";
import { lerTexto, lerCsvBling, lerMicrovix, detectarTipo, lerHistoricoVendas, NOMES_TIPO, type TipoPlanilha } from "@/lib/parsers";
import { isoDia, numero, dataBR } from "@/lib/format";

type Item = { arquivo: File; tipo: TipoPlanilha | null; linhas: unknown[]; status: "pronto" | "enviando" | "ok" | "erro"; msg?: string };
type Upload = { id: number; tipo: TipoPlanilha; arquivo: string; enviado_em: string; data_referencia: string; linhas_lidas: number; linhas_importadas: number; linhas_removidas: Record<string, number> | null };

const COR: Record<TipoPlanilha, string> = { vendas_bling: "var(--azul)", estoque_bling: "var(--verde)", estoque_microvix: "var(--laranja)", vendas_historico: "var(--roxo)" };
const LOTE = 1500; // vendas são enviadas em lotes
const LOTE_HIST = 2000;

export default function UploadDiario() {
  const { podeEditar } = useSessao();
  const [itens, setItens] = useState<Item[]>([]);
  const [dataRef, setDataRef] = useState(isoDia(new Date()));
  const [sobre, setSobre] = useState(false);
  const [historico, setHistorico] = useState<Upload[]>([]);
  const entrada = useRef<HTMLInputElement>(null);

  async function carregarHistorico() {
    const { data } = await supabase.from("uploads").select("*").order("enviado_em", { ascending: false }).limit(30);
    setHistorico((data as Upload[]) || []);
  }
  useEffect(() => { carregarHistorico(); }, []);

  async function adicionar(lista: FileList | null) {
    if (!lista) return;
    const novos: Item[] = [];
    for (const arquivo of Array.from(lista)) {
      if (/\.xlsx$/i.test(arquivo.name)) {
        try {
          const linhas = await lerHistoricoVendas(arquivo);
          novos.push({ arquivo, tipo: "vendas_historico", linhas, status: "pronto" });
        } catch (e: unknown) {
          novos.push({ arquivo, tipo: null, linhas: [], status: "erro", msg: e instanceof Error ? e.message : String(e) });
        }
        continue;
      }
      const texto = await lerTexto(arquivo);
      const tipo = detectarTipo(texto);
      let linhas: unknown[] = [];
      if (tipo === "estoque_microvix") linhas = lerMicrovix(texto);
      else if (tipo) linhas = lerCsvBling(texto);
      novos.push({ arquivo, tipo, linhas, status: tipo ? "pronto" : "erro", msg: tipo ? undefined : "Não reconheci esta planilha." });
    }
    setItens((v) => [...v, ...novos]);
  }

  function atualizar(i: number, p: Partial<Item>) { setItens((v) => v.map((x, j) => (j === i ? { ...x, ...p } : x))); }

  async function enviar() {
    for (let i = 0; i < itens.length; i++) {
      const it = itens[i];
      if (it.status !== "pronto" || !it.tipo) continue;
      atualizar(i, { status: "enviando" });
      try {
        if (it.tipo === "vendas_historico") {
          let imp = 0, fora = 0, upload: number | null = null;
          for (let k = 0; k < it.linhas.length; k += LOTE_HIST) {
            const { data, error } = await supabase.rpc("importar_historico_vendas", { p_linhas: it.linhas.slice(k, k + LOTE_HIST), p_upload: upload, p_arquivo: it.arquivo.name });
            if (error) throw error;
            const r = data as { upload_id: number; importadas: number; fora_do_periodo: number };
            upload = r.upload_id; imp += r.importadas; fora += r.fora_do_periodo;
            atualizar(i, { msg: `Enviando… ${Math.min(100, Math.round(((k + LOTE_HIST) / it.linhas.length) * 100))}%` });
          }
          atualizar(i, { status: "ok", msg: `${numero(imp)} linhas importadas${fora ? ` · ${numero(fora)} ignoradas (período que já vem do Bling)` : ""}` });
        } else if (it.tipo === "vendas_bling") {
          let imp = 0; const rem: Record<string, number> = {};
          for (let k = 0; k < it.linhas.length; k += LOTE) {
            const { data, error } = await supabase.rpc("importar_vendas_bling", { p_linhas: it.linhas.slice(k, k + LOTE), p_arquivo: it.arquivo.name });
            if (error) throw error;
            imp += data.importadas;
            for (const [m, n] of Object.entries(data.removidas || {})) rem[m] = (rem[m] || 0) + Number(n);
          }
          const r = Object.entries(rem).map(([m, n]) => `${n} ${m}`).join(", ");
          atualizar(i, { status: "ok", msg: `${numero(imp)} linhas importadas${r ? ` · removidas: ${r}` : ""}` });
        } else {
          const fn = it.tipo === "estoque_bling" ? "importar_estoque_bling" : "importar_estoque_microvix";
          const { data, error } = await supabase.rpc(fn, { p_linhas: it.linhas, p_data: dataRef, p_arquivo: it.arquivo.name });
          if (error) throw error;
          atualizar(i, { status: "ok", msg: `${numero(data.importadas)} produtos importados para ${dataBR(dataRef)}` });
        }
      } catch (e: unknown) {
        atualizar(i, { status: "erro", msg: e instanceof Error ? e.message : (e as { message?: string })?.message || String(e) });
      }
    }
    carregarHistorico();
  }

  if (!podeEditar) return <div className="vazio">Você não tem permissão para enviar planilhas.</div>;
  const prontos = itens.filter((i) => i.status === "pronto").length;

  return (
    <>
      <div className="topo"><Titulo leve="Upload" forte="Diário" sub="Arraste as planilhas do dia: vendas do Bling, estoque do Bling e estoque do Microvix. O tipo é detectado automaticamente." /></div>
      <div className="grade">
        <Cartao classe="c8" titulo="Planilhas" expansivel={false}>
          <div className={`soltar ${sobre ? "sobre" : ""}`} onClick={() => entrada.current?.click()}
            onDragOver={(e) => { e.preventDefault(); setSobre(true); }} onDragLeave={() => setSobre(false)}
            onDrop={(e) => { e.preventDefault(); setSobre(false); adicionar(e.dataTransfer.files); }}>
            <strong>Arraste os arquivos aqui ou clique para escolher</strong>.csv do Bling, .xls do Microvix ou .xlsx do histórico
            <input ref={entrada} type="file" multiple accept=".csv,.xls,.xlsx,.html,.txt" hidden onChange={(e) => { adicionar(e.target.files); e.target.value = ""; }} />
          </div>
          {itens.length > 0 && (
            <div style={{ marginTop: 20 }}>
              {itens.map((it, i) => (
                <div key={i} className="barra-lista" style={{ cursor: "default", gridTemplateColumns: "auto 1fr auto" }}>
                  <span className="kpi-ico" style={{ background: it.tipo ? COR[it.tipo] : "var(--texto-suave)", width: 28, height: 28, fontSize: 12 }}>
                    {it.status === "ok" ? "✓" : it.status === "erro" ? "!" : it.status === "enviando" ? "…" : "⇪"}</span>
                  <span style={{ fontSize: 13 }}><strong>{it.arquivo.name}</strong><br />
                    <span className="cartao-sub">{it.tipo ? `${NOMES_TIPO[it.tipo]} · ${numero(it.linhas.length)} linhas` : ""}</span>
                    {it.msg && <span className={`cartao-sub`} style={{ display: "block", color: it.status === "erro" ? "var(--rosa)" : "var(--verde)" }}>{it.msg}</span>}</span>
                  {it.status === "pronto" ? <button className="botao" onClick={() => setItens(itens.filter((_, j) => j !== i))}>Remover</button> : <span />}
                </div>
              ))}
              <div className="acoes" style={{ marginTop: 16, justifyContent: "flex-end" }}>
                <button className="botao" onClick={() => setItens([])}>Limpar lista</button>
                <button className="botao primario" disabled={!prontos} onClick={enviar}>Importar {prontos} planilha(s)</button>
              </div>
            </div>
          )}
        </Cartao>
        <Cartao classe="c4" titulo="Data do estoque" sub="Usada para as planilhas de estoque" expansivel={false}>
          <input type="date" className="campo" value={dataRef} onChange={(e) => setDataRef(e.target.value)} />
          <p className="cartao-sub" style={{ marginTop: 14, lineHeight: 1.6 }}>
            Vendas: reenviar a mesma nota atualiza em vez de duplicar. Notas canceladas, loja “-” e clientes AMAZON/PULZ são removidos automaticamente.<br /><br />
            Estoques: reenviar no mesmo dia substitui a foto anterior.</p>
        </Cartao>
        <Cartao classe="c12" titulo="Histórico de uploads" sub="Últimos 30 envios">
          <div className="rolagem">
            <table className="tabela">
              <thead><tr><th>Enviado em</th><th>Tipo</th><th>Arquivo</th><th>Referência</th><th className="num">Lidas</th><th className="num">Importadas</th><th>Removidas</th></tr></thead>
              <tbody>{historico.map((h) => (
                <tr key={h.id}><td>{new Date(h.enviado_em).toLocaleString("pt-BR")}</td><td>{NOMES_TIPO[h.tipo]}</td><td>{h.arquivo}</td>
                  <td>{dataBR(h.data_referencia)}</td><td className="num">{numero(h.linhas_lidas)}</td><td className="num">{numero(h.linhas_importadas)}</td>
                  <td className="cartao-sub">{h.linhas_removidas ? Object.entries(h.linhas_removidas).map(([m, n]) => `${n} ${m}`).join(", ") : ""}</td></tr>
              ))}</tbody>
            </table>
            {!historico.length && <div className="vazio">Nenhum upload ainda.</div>}
          </div>
        </Cartao>
      </div>
    </>
  );
}
