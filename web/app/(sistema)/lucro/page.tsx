"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { supabase } from "@/lib/supabase";
import { Titulo } from "@/components/Titulo";
import { Cartao, Alternar } from "@/components/Cartao";
import { useSessao } from "@/components/Sessao";
import { intervalo, type Preset } from "@/lib/periodo";
import { lerTexto } from "@/lib/parsers";
import { csvCustos, lerCsvCustos, lerValor, mostrarValor, outroFrete, pendencias, semTaxas, TAXAS, type PainelLucro } from "@/lib/lucro";
import { moeda, numero, dataBR } from "@/lib/format";

const LINHAS_INICIAIS = 100;
const chaveTaxa = (canal: string, taxa: string) => `${canal}|${taxa}`;
const margem = (lucro: number, venda: number) => (Number(venda) ? `${((Number(lucro) / Number(venda)) * 100).toFixed(1).replace(".", ",")}%` : "–");

function Valor({ rotulo, valor, onChange, max, opcional }: { rotulo: string; valor: string; onChange: (v: string) => void; max?: number; opcional?: boolean }) {
  const v = lerValor(valor);
  const invalido = v === undefined || (max !== undefined && v !== null && v > max);
  return <input className="campo valor" inputMode="decimal" aria-label={rotulo} aria-invalid={invalido} placeholder={opcional ? "–" : "Falta"} value={valor} onChange={(e) => onChange(e.target.value)} />;
}

export default function Lucro() {
  const { podeEditar, ehAdmin } = useSessao();
  const [preset, setPreset] = useState<Preset>("30d");
  const [[inicio, fim], setPeriodo] = useState<[string, string]>(() => intervalo("30d", new Date()));
  const [dados, setDados] = useState<PainelLucro | null>(null);
  const [carregando, setCarregando] = useState(true);
  const [msg, setMsg] = useState<{ tipo: "ok" | "erro"; t: string } | null>(null);
  // O que foi digitado e ainda não foi salvo
  const [custos, setCustos] = useState<Record<string, string>>({});
  const [taxas, setTaxas] = useState<Record<string, string>>({});
  const [gravando, setGravando] = useState(false);
  const [busca, setBusca] = useState("");
  const [soFaltando, setSoFaltando] = useState(false);
  const [verTodos, setVerTodos] = useState(false);
  const arquivo = useRef<HTMLInputElement>(null);
  const pedido = useRef(0);

  const periodoValido = !!inicio && !!fim && inicio <= fim;
  const carregar = useCallback(async () => {
    if (!periodoValido) return;
    const este = ++pedido.current;
    setCarregando(true);
    const { data, error } = await supabase.rpc("painel_lucro", { p_inicio: inicio, p_fim: fim });
    if (este !== pedido.current) return;
    if (error) setMsg({ tipo: "erro", t: "Não foi possível carregar a tela de lucro. Atualize a página." });
    else setDados(data as PainelLucro);
    setCarregando(false);
  }, [inicio, fim, periodoValido]);
  useEffect(() => { carregar(); }, [carregar]);

  const visiveis = useMemo(() => {
    const termos = busca.toLowerCase().split(/\s+/).filter(Boolean);
    return (dados?.produtos || []).filter((p) => (!soFaltando || p.custo == null)
      && termos.every((w) => `${p.codigo} ${p.produto ?? ""}`.toLowerCase().includes(w)));
  }, [dados, busca, soFaltando]);

  async function concluir(erro: unknown, ok: string) {
    setGravando(false);
    if (erro) { setMsg({ tipo: "erro", t: "Não foi possível salvar. Tente de novo." }); return false; }
    setMsg({ tipo: "ok", t: ok });
    await carregar();
    return true;
  }

  async function salvarCustos() {
    const lidos = Object.entries(custos).map(([codigo, t]) => ({ codigo, custo: lerValor(t) }));
    const ruim = lidos.find((l) => l.custo === undefined);
    if (ruim) { setMsg({ tipo: "erro", t: `O custo do produto ${ruim.codigo} não é um valor válido. Use, por exemplo, 12,50.` }); return; }
    setGravando(true); setMsg(null);
    const agora = new Date().toISOString();
    const novos = lidos.filter((l) => l.custo !== null).map((l) => ({ ...l, atualizado_em: agora }));
    const apagar = lidos.filter((l) => l.custo === null).map((l) => l.codigo);
    let erro: unknown = null;
    if (novos.length) erro = (await supabase.from("custos_produtos").upsert(novos)).error;
    // Em partes, porque os códigos vão no endereço da chamada
    for (let i = 0; !erro && i < apagar.length; i += 100) erro = (await supabase.from("custos_produtos").delete().in("codigo", apagar.slice(i, i + 100))).error;
    if (await concluir(erro, "Custos salvos.")) setCustos({});
  }

  async function salvarTaxas() {
    if (!dados) return;
    const linhas = dados.canais.filter((c) => TAXAS.some((t) => chaveTaxa(c.canal, t.id) in taxas)).map((c) => ({
      canal: c.canal, atualizado_em: new Date().toISOString(),
      ...Object.fromEntries(TAXAS.map((t) => { const d = taxas[chaveTaxa(c.canal, t.id)]; return [t.id, d === undefined ? c[t.id] : lerValor(d)]; })),
    } as Record<string, string | number | null | undefined>));
    for (const l of linhas) {
      const ruim = TAXAS.find((t) => l[t.id] === undefined || (t.id.endsWith("_pct") && Number(l[t.id]) > 100));
      if (ruim) { setMsg({ tipo: "erro", t: `${l.canal}: o valor de "${ruim.nome}" não é válido.` }); return; }
    }
    setGravando(true); setMsg(null);
    const { error } = await supabase.from("taxas_canais").upsert(linhas);
    if (await concluir(error, "Taxas salvas.")) setTaxas({});
  }

  async function liberar(sim: boolean) {
    setGravando(true); setMsg(null);
    const { data, error } = await supabase.from("parametros").update({ valor: sim ? 1 : 0 }).eq("chave", "lucro_liberado").select();
    await concluir(error || !data?.length, sim ? "Lucro liberado para todos os usuários." : "Lucro em espera de novo.");
  }

  function exportar() {
    const a = document.createElement("a");
    a.href = URL.createObjectURL(new Blob([csvCustos(visiveis)], { type: "text/csv;charset=utf-8" }));
    a.download = "custos_produtos.csv"; a.click();
  }

  async function importar(f: File) {
    try {
      const { custos: lidos, invalidos } = lerCsvCustos(await lerTexto(f));
      const conhecidos = new Set(dados?.produtos.map((p) => p.codigo));
      const fora = Object.keys(lidos).filter((c) => !conhecidos.has(c)).length;
      setCustos((a) => ({ ...a, ...lidos }));
      setMsg({ tipo: invalidos.length ? "erro" : "ok", t: `${numero(Object.keys(lidos).length)} custos lidos da planilha. Confira e clique em Salvar custos.`
        + (fora ? ` ${numero(fora)} são de códigos sem venda no período e não aparecem na lista.` : "")
        + (invalidos.length ? ` Ficaram de fora ${numero(invalidos.length)} com valor inválido: ${invalidos.slice(0, 5).join(", ")}${invalidos.length > 5 ? "…" : ""}.` : "") });
    } catch {
      setMsg({ tipo: "erro", t: "Planilha não reconhecida. Baixe a planilha de custos, preencha a coluna Custo completo e salve como CSV." });
    }
  }

  const p = dados && pendencias(dados);
  const completo = !!p && p.produtos > 0 && p.comCusto === p.produtos && p.comTaxas === p.canais;
  const nCustos = Object.keys(custos).length, nTaxas = Object.keys(taxas).length;
  const liberado = !!dados?.liberado;

  return (
    <>
      <div className="topo">
        <Titulo leve="Lucro" forte="Real" sub={dados?.ultima_venda ? `Por canal e por produto · vendas até ${dataBR(dados.ultima_venda)}` : undefined} />
        <div style={{ display: "flex", flexDirection: "column", gap: 10, alignItems: "flex-end" }}>
          <Alternar<Preset> valor={preset} onChange={(v) => { setPreset(v); if (v !== "custom") setPeriodo(intervalo(v, new Date())); }} opcoes={[
            { v: "30d", nome: "30 dias" }, { v: "mes", nome: "Mês atual" }, { v: "mes_ant", nome: "Mês anterior" }, { v: "ano", nome: "Ano" }, { v: "custom", nome: "Período" }]} />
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

      {!dados || !p ? carregando && <div className="vazio">Carregando…</div> : (
        <div className={`grade ${carregando ? "carregando" : ""}`}>
          <Cartao classe="c6" expansivel={false}>
            <div className="kpi-rotulo">Situação</div>
            <div className="kpi-valor">{liberado ? "Liberado" : "Em espera"}</div>
            <div className="cartao-sub">{liberado
              ? "O lucro só aparece onde todos os custos e taxas foram informados."
              : completo ? "Os dados deste período estão completos." : "Nenhum lucro é calculado até os custos e as taxas ficarem completos."}</div>
            {ehAdmin && (liberado || completo) && <button className={`botao ${liberado ? "" : "primario"}`} style={{ marginTop: 14 }} disabled={gravando}
              onClick={() => liberar(!liberado)}>{liberado ? "Voltar para espera" : "Liberar lucro"}</button>}
          </Cartao>
          <Cartao classe="c3" expansivel={false}>
            <div className="kpi-rotulo">Produtos com custo completo</div>
            <div className="kpi-valor">{numero(p.comCusto)} de {numero(p.produtos)}</div>
            <div className="cartao-sub">{Math.floor(p.vendaComCusto)}% do valor vendido no período</div>
          </Cartao>
          <Cartao classe="c3" expansivel={false}>
            <div className="kpi-rotulo">Canais com taxas completas</div>
            <div className="kpi-valor">{numero(p.comTaxas)} de {numero(p.canais)}</div>
            <div className="cartao-sub">Canais com venda no período</div>
          </Cartao>

          <Cartao classe="c12" expansivel={false} titulo="Por canal" sub="Use a média de cada canal. O frete pode ser em % ou por pedido. Se um custo não existe, digite 0; vazio conta como falta."
            acoes={nTaxas > 0 && <><button className="botao" disabled={gravando} onClick={() => setTaxas({})}>Descartar</button>
              <button className="botao primario" disabled={gravando} onClick={salvarTaxas}>Salvar taxas</button></>}>
            <div className="rolagem">
              <table className="tabela">
                <thead><tr><th>Canal</th><th className="num">Vendido</th>{TAXAS.map((t) => <th key={t.id} className="num" title={t.dica}>{t.nome}</th>)}
                  <th className="num">Lucro</th><th className="num">Margem</th></tr></thead>
                <tbody>{dados.canais.map((c) => (
                  <tr key={c.canal}>
                    <td>{c.canal}<div className="cartao-sub">{numero(c.pedidos)} {Number(c.pedidos) === 1 ? "pedido" : "pedidos"}</div></td>
                    <td className="num">{moeda(c.faturamento)}</td>
                    {TAXAS.map((t) => {
                      const k = chaveTaxa(c.canal, t.id), outro = outroFrete(t.id);
                      const opcional = !!outro && (taxas[chaveTaxa(c.canal, outro)] ?? mostrarValor(c[outro])) !== "";
                      return <td key={t.id} className="num">{podeEditar
                        ? <Valor rotulo={`${t.nome}, ${c.canal}`} valor={taxas[k] ?? mostrarValor(c[t.id])} max={t.id.endsWith("_pct") ? 100 : undefined} opcional={opcional} onChange={(v) => setTaxas((a) => ({ ...a, [k]: v }))} />
                        : c[t.id] == null ? <span className="cartao-sub">{opcional ? "–" : "falta"}</span> : mostrarValor(c[t.id])}</td>;
                    })}
                    {c.resultado ? <>
                      <td className="num" style={{ fontWeight: 700 }} title={`Produto ${moeda(c.resultado.custo)} · Comissão e taxas ${moeda(c.resultado.comissao)} · Frete ${moeda(c.resultado.frete)} · Imposto ${moeda(c.resultado.imposto)} · Anúncios ${moeda(c.resultado.anuncios)}`}>{moeda(c.resultado.lucro)}</td>
                      <td className="num">{margem(c.resultado.lucro, c.faturamento)}</td>
                    </> : <td className="num cartao-sub" colSpan={2}>{semTaxas(c).length ? "faltam taxas" : Number(c.produtos_sem_custo) ? `sem custo: ${numero(c.produtos_sem_custo)}` : "em espera"}</td>}
                  </tr>))}</tbody>
              </table>
              {!dados.canais.length && <div className="vazio">Nenhuma venda no período.</div>}
            </div>
          </Cartao>

          <Cartao classe="c12" expansivel={false} titulo="Por produto"
            sub="Custo completo é o custo total da peça. O do Bling aparece só para consulta e não entra no lucro."
            acoes={<><input className="campo" style={{ width: 220 }} placeholder="Buscar código, produto…" aria-label="Buscar produto" value={busca} onChange={(e) => setBusca(e.target.value)} />
              <button className={`botao ${soFaltando ? "ativo" : ""}`} aria-pressed={soFaltando} onClick={() => setSoFaltando(!soFaltando)}>Sem custo ({numero(p.produtos - p.comCusto)})</button></>}>
            <div className="acoes" style={{ marginBottom: 14, flexWrap: "wrap" }}>
              <button className="botao" onClick={exportar} disabled={!visiveis.length}>Baixar planilha de custos</button>
              {podeEditar && <>
                <button className="botao" onClick={() => arquivo.current?.click()}>Enviar planilha preenchida</button>
                <input ref={arquivo} type="file" accept=".csv" hidden aria-label="Planilha de custos" onChange={(e) => { const f = e.target.files?.[0]; if (f) importar(f); e.target.value = ""; }} />
                {nCustos > 0 && <><button className="botao primario" disabled={gravando} onClick={salvarCustos}>Salvar custos ({numero(nCustos)})</button>
                  <button className="botao" disabled={gravando} onClick={() => setCustos({})}>Descartar</button></>}
              </>}
            </div>
            <div className="rolagem" style={{ maxHeight: 640 }}>
              <table className="tabela">
                <thead><tr><th>Código</th><th>Produto</th><th className="num">Peças</th><th className="num">Vendido</th>
                  <th className="num" title="Último custo que veio nas notas do Bling">Custo no Bling</th><th className="num">Custo completo (R$)</th>
                  <th className="num">Lucro</th><th className="num">Margem</th></tr></thead>
                <tbody>{visiveis.slice(0, verTodos ? undefined : LINHAS_INICIAIS).map((x) => (
                  <tr key={x.codigo}>
                    <td>{x.codigo || <span className="cartao-sub">sem código</span>}</td><td>{x.produto}</td>
                    <td className="num">{numero(x.unidades)}</td><td className="num">{moeda(x.faturamento)}</td>
                    <td className="num">{x.custo_bling == null ? "–" : moeda(x.custo_bling)}</td>
                    <td className="num">{podeEditar
                      ? <Valor rotulo={`Custo completo de ${x.codigo}`} valor={custos[x.codigo] ?? mostrarValor(x.custo)} onChange={(v) => setCustos((a) => ({ ...a, [x.codigo]: v }))} />
                      : x.custo == null ? <span className="cartao-sub">falta</span> : moeda(x.custo)}</td>
                    {x.lucro != null
                      ? <><td className="num" style={{ fontWeight: 700 }}>{moeda(x.lucro)}</td><td className="num">{margem(x.lucro, x.faturamento)}</td></>
                      : <td className="num cartao-sub" colSpan={2}>{x.custo == null ? "falta custo" : liberado ? "faltam taxas" : "em espera"}</td>}
                  </tr>))}</tbody>
              </table>
              {!verTodos && visiveis.length > LINHAS_INICIAIS && <div className="vazio"><button className="botao" onClick={() => setVerTodos(true)}>Mostrar todos os {numero(visiveis.length)} produtos</button></div>}
              {!visiveis.length && <div className="vazio">Nenhum produto aqui.</div>}
            </div>
          </Cartao>
        </div>
      )}
    </>
  );
}
