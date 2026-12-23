"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { supabase } from "@/lib/supabase";
import { Titulo } from "@/components/Titulo";
import { Cartao, Alternar } from "@/components/Cartao";
import { FormCampanha } from "@/components/FormCampanha";
import { CartaoCampanha } from "@/components/CartaoCampanha";
import { useSessao } from "@/components/Sessao";
import { situacao, type Campanha, type Detalhe, type PainelCampanhas, type ProdutoCampanha, type Situacao } from "@/lib/campanhas";
import { dataBR } from "@/lib/format";

type Edicao = { campanha: Campanha | null; produtos: ProdutoCampanha[] };
type Filtro = Situacao | "todas";
const VAZIO: Record<Filtro, string> = {
  ativa: "Nenhuma campanha ativa", programada: "Nenhuma campanha programada", encerrada: "Nenhuma campanha encerrada", todas: "Nenhuma campanha cadastrada",
};

export default function Campanhas() {
  const { podeEditar } = useSessao();
  const [dados, setDados] = useState<PainelCampanhas | null>(null);
  const [filtro, setFiltro] = useState<Filtro>("ativa");
  const [canal, setCanal] = useState("");
  const [edicao, setEdicao] = useState<Edicao | null>(null);
  const [msg, setMsg] = useState<{ tipo: "ok" | "erro"; t: string } | null>(null);
  const topo = useRef<HTMLDivElement>(null);

  const carregar = useCallback(async () => {
    const { data, error } = await supabase.rpc("painel_campanhas");
    if (error) setMsg({ tipo: "erro", t: "Não foi possível carregar as campanhas. Atualize a página." });
    else setDados(data as PainelCampanhas);
  }, []);
  useEffect(() => { carregar(); }, [carregar]);

  async function editar(campanha: Campanha) {
    setMsg(null);
    const { data, error } = await supabase.rpc("campanha_detalhe", { p_id: campanha.id });
    if (error) { setMsg({ tipo: "erro", t: "Não foi possível abrir a campanha. Tente de novo." }); return; }
    setEdicao({ campanha, produtos: campanha.todos_produtos ? [] : (data as Detalhe).produtos });
    topo.current?.scrollIntoView({ behavior: "smooth" });
  }
  async function excluir(campanha: Campanha) {
    const { error } = await supabase.from("campanhas").delete().eq("id", campanha.id);
    setMsg(error ? { tipo: "erro", t: "Não foi possível excluir a campanha." } : { tipo: "ok", t: `Campanha “${campanha.nome}” excluída.` });
    if (edicao?.campanha?.id === campanha.id) setEdicao(null);
    carregar();
  }

  const campanhas = dados?.campanhas || [];
  const conta = (f: Filtro) => campanhas.filter((c) => (!canal || c.canal === canal) && (f === "todas" || situacao(c) === f));
  const visiveis = conta(filtro);
  // Abas: canais em uso e os que têm campanha guardada
  const canais = [...new Set([...(dados?.canais || []).map((c) => c.nome), ...campanhas.map((c) => c.canal)])];
  const grupos = canais.map((nome) => ({ nome, itens: visiveis.filter((c) => c.canal === nome) })).filter((g) => g.itens.length);

  return (
    <>
      <div className="topo" ref={topo}>
        <Titulo leve="Campanhas por" forte="Canal" sub={dados?.ultima_venda ? `Vendas atualizadas até ${dataBR(dados.ultima_venda)}, pela data da nota` : undefined} />
        {podeEditar && !edicao && dados && <button className="botao primario" onClick={() => { setMsg(null); setEdicao({ campanha: null, produtos: [] }); }}>Nova campanha</button>}
      </div>
      {msg && <div role={msg.tipo === "erro" ? "alert" : "status"} className={`aviso ${msg.tipo}`} style={{ marginBottom: 20 }}>{msg.t}</div>}
      {edicao && dados && (
        <div style={{ marginBottom: 28 }}>
          <Cartao titulo={edicao.campanha ? "Editar campanha" : "Nova campanha"} expansivel={false}>
            <FormCampanha key={edicao.campanha?.id ?? "nova"} campanha={edicao.campanha} produtosIniciais={edicao.produtos} canais={dados.canais} canalInicial={canal}
              aoCancelar={() => setEdicao(null)} aoSalvar={(nome) => { setEdicao(null); setMsg({ tipo: "ok", t: `Campanha “${nome}” salva.` }); carregar(); }} />
          </Cartao>
        </div>
      )}
      <div style={{ display: "grid", gap: 14, marginBottom: 24 }}>
        <Alternar<Filtro> valor={filtro} onChange={setFiltro} opcoes={[
          { v: "ativa", nome: `Ativas (${conta("ativa").length})` }, { v: "programada", nome: `Programadas (${conta("programada").length})` },
          { v: "encerrada", nome: `Encerradas (${conta("encerrada").length})` }, { v: "todas", nome: `Todas (${conta("todas").length})` }]} />
        <div className="acoes" style={{ flexWrap: "wrap" }} role="group" aria-label="Filtrar por canal">
          {["", ...canais].map((nome) => (
            <button key={nome} className={`botao ${canal === nome ? "ativo" : ""}`} aria-pressed={canal === nome} onClick={() => setCanal(nome)}>{nome || "Todos os canais"}</button>))}
        </div>
      </div>
      {!dados ? !msg && <div className="vazio">Carregando…</div> : grupos.map((g) => (
        <div key={g.nome} style={{ marginBottom: 32 }}>
          <h2 className="canal-titulo">{g.nome}</h2>
          <div className="grade">{g.itens.map((c) => (
            <CartaoCampanha key={c.id} c={c} podeEditar={podeEditar} onEditar={() => editar(c)} onExcluir={() => excluir(c)} />))}</div>
        </div>
      ))}
      {dados && !grupos.length && <div className="vazio">{VAZIO[filtro]}{canal && ` em ${canal}`}.</div>}
    </>
  );
}
