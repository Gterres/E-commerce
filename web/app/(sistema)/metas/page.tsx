"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { supabase } from "@/lib/supabase";
import { Titulo } from "@/components/Titulo";
import { Cartao } from "@/components/Cartao";
import { CartaoMeta } from "@/components/CartaoMeta";
import { FormMetas } from "@/components/FormMetas";
import { useSessao } from "@/components/Sessao";
import { dataBR, isoDia, moeda, pct } from "@/lib/format";
import { nomeMes, somaMeses, type MetaCanal, type PainelMetas } from "@/lib/metas";

const soma = (l: MetaCanal[], k: "meta" | "realizado" | "projecao") => l.reduce((s, c) => s + Number(c[k] ?? 0), 0);

export default function Metas() {
  const { podeEditar } = useSessao();
  const [mes, setMes] = useState(() => isoDia(new Date()).slice(0, 8) + "01");
  const [dados, setDados] = useState<PainelMetas | null>(null);
  const [editando, setEditando] = useState(false);
  const [msg, setMsg] = useState<{ tipo: "ok" | "erro"; t: string } | null>(null);
  const pedido = useRef(0);

  const carregar = useCallback(async () => {
    const n = ++pedido.current;
    const { data, error } = await supabase.rpc("painel_metas", { p_mes: mes });
    if (n !== pedido.current) return; // já trocou de mês
    if (error) { setDados(null); setMsg({ tipo: "erro", t: "Não foi possível carregar as metas. Atualize a página." }); }
    else setDados(data as PainelMetas);
  }, [mes]);
  useEffect(() => { carregar(); }, [carregar]);

  function irPara(m: string) { setMsg(null); setEditando(false); setMes(m); }

  const carregando = !dados || dados.mes !== mes;
  const canais = dados?.canais || [];
  const comMeta = canais.filter((c) => c.meta !== null);
  const semMeta = canais.filter((c) => c.meta === null);
  // Com metas, os totais comparam só os canais que têm meta; o resto aparece à parte
  const base = comMeta.length ? comMeta : canais;
  const meta = soma(comMeta, "meta"), realizado = soma(base, "realizado"), projecao = soma(base, "projecao");
  const aberto = (dados?.dias_restantes ?? 0) > 0;
  const futuro = !!dados && dados.mes > dados.mes_atual;
  const falta = meta - realizado;
  const quais = comMeta.length ? `${comMeta.length} ${comMeta.length === 1 ? "canal com meta" : "canais com meta"}` : "Todos os canais";

  return (
    <>
      <div className="topo">
        <Titulo leve="Metas por" forte="Canal" sub={dados?.ultima_venda ? `Vendas atualizadas até ${dataBR(dados.ultima_venda)}, pela data da nota` : undefined} />
        <div className="acoes" style={{ flexWrap: "wrap" }}>
          <button className="botao" aria-label="Mês anterior" onClick={() => irPara(somaMeses(mes, -1))}>‹</button>
          <strong aria-live="polite" style={{ minWidth: 150, textAlign: "center", fontSize: 14 }}>{nomeMes(mes)}</strong>
          <button className="botao" aria-label="Próximo mês" onClick={() => irPara(somaMeses(mes, 1))}>›</button>
          {podeEditar && !editando && !carregando && <button className="botao primario" onClick={() => { setMsg(null); setEditando(true); }}>{comMeta.length ? "Editar metas" : "Definir metas"}</button>}
        </div>
      </div>
      {msg && <div role={msg.tipo === "erro" ? "alert" : "status"} className={`aviso ${msg.tipo}`} style={{ marginBottom: 20 }}>{msg.t}</div>}
      {carregando ? !msg && <div className="vazio">Carregando…</div> : (
        <>
          {editando && (
            <div style={{ marginBottom: 28 }}>
              <Cartao titulo={`Metas de ${nomeMes(mes)}`} sub="Deixe em branco o canal que não tem meta" expansivel={false}>
                <FormMetas dados={dados} aoCancelar={() => setEditando(false)}
                  aoSalvar={() => { setEditando(false); setMsg({ tipo: "ok", t: `Metas de ${nomeMes(mes)} salvas.` }); carregar(); }} />
              </Cartao>
            </div>
          )}
          <div className="grade" style={{ marginBottom: 28 }}>
            <Cartao classe="c3" expansivel={false}>
              <span className="kpi-rotulo">Meta do mês</span>
              <div className="kpi-valor">{comMeta.length ? moeda(meta) : "Sem meta"}</div><div className="cartao-sub">{comMeta.length ? quais : "Nenhum canal tem meta neste mês"}</div>
            </Cartao>
            <Cartao classe="c3" expansivel={false}>
              <span className="kpi-rotulo">Vendido no mês</span>
              <div className="kpi-valor">{moeda(realizado)}</div><div className="cartao-sub">{meta ? `${pct(Math.floor((realizado / meta) * 100))} da meta` : quais}</div>
            </Cartao>
            <Cartao classe="c3" expansivel={false}>
              <span className="kpi-rotulo">{meta && falta <= 0 ? "Passou da meta em" : aberto || !meta ? "Falta vender" : "Faltou"}</span>
              <div className="kpi-valor">{meta ? moeda(Math.abs(falta)) : "–"}</div>
              <div className="cartao-sub">{!meta ? "Depende da meta" : falta > 0 && aberto && !futuro ? `${moeda(falta / dados.dias_restantes)} por dia até o fim do mês` : quais}</div>
            </Cartao>
            <Cartao classe="c3" expansivel={false}>
              <span className="kpi-rotulo">{aberto ? "Projeção de fechamento" : "Fechou em"}</span>
              <div className="kpi-valor">{futuro ? "–" : moeda(projecao)}</div>
              <div className="cartao-sub">{futuro ? "O mês ainda não começou" : meta ? `${pct(Math.floor((projecao / meta) * 100))} da meta` : quais}</div>
            </Cartao>
          </div>
          <div className="grade">{[...comMeta, ...semMeta].map((c) => <CartaoMeta key={c.canal} c={c} diasRestantes={dados.dias_restantes} />)}</div>
          {aberto && !futuro && <p className="subtitulo" style={{ marginTop: 24, maxWidth: 760 }}>
            A projeção soma o que já foi vendido com a média das últimas 4 semanas para cada dia da semana que falta. Ela não prevê feriados nem campanhas, e varia mais nos canais com poucas vendas.</p>}
        </>
      )}
    </>
  );
}
