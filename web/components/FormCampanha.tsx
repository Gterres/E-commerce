"use client";
import { useState } from "react";
import { supabase } from "@/lib/supabase";
import type { Campanha, Canal, ProdutoCampanha } from "@/lib/campanhas";
import { isoDia } from "@/lib/format";
import { SeletorProdutos } from "@/components/SeletorProdutos";

export function FormCampanha({ campanha, produtosIniciais, canais, canalInicial, aoSalvar, aoCancelar }: {
  campanha: Campanha | null; produtosIniciais: ProdutoCampanha[]; canais: Canal[]; canalInicial: string;
  aoSalvar: (nome: string) => void; aoCancelar: () => void;
}) {
  const [nome, setNome] = useState(campanha?.nome ?? "");
  const [canal, setCanal] = useState(campanha?.canal ?? canalInicial);
  const [incluirFulfillment, setIncluirFulfillment] = useState(campanha?.incluir_fulfillment ?? true);
  const [inicio, setInicio] = useState(campanha?.inicio ?? isoDia(new Date()));
  const [fim, setFim] = useState(campanha?.fim ?? "");
  const [descricao, setDescricao] = useState(campanha?.descricao ?? "");
  const [minPecas, setMinPecas] = useState(String(campanha?.min_pecas ?? 1));
  const [todos, setTodos] = useState(campanha?.todos_produtos ?? false);
  const [produtos, setProdutos] = useState<ProdutoCampanha[]>(produtosIniciais);
  const [ocupado, setOcupado] = useState(false);
  const [erro, setErro] = useState("");
  // Uma campanha antiga pode ser de um canal que já não vende
  const opcoes = canais.some((c) => c.nome === canal) || !canal ? canais : [{ nome: canal, fulfillment: [] }, ...canais];
  const fulfillment = canais.find((c) => c.nome === canal)?.fulfillment ?? [];

  async function salvar(e: React.FormEvent) {
    e.preventDefault(); setErro("");
    if (!todos && !produtos.length) { setErro("Escolha ao menos um produto ou marque todos os produtos do canal."); return; }
    setOcupado(true);
    const { error } = await supabase.rpc("salvar_campanha", {
      p_id: campanha?.id ?? null, p_nome: nome, p_canal: canal, p_incluir_fulfillment: incluirFulfillment,
      p_inicio: inicio, p_fim: fim || null, p_descricao: descricao, p_min_pecas: Number(minPecas), p_todos_produtos: todos,
      p_produtos: todos ? [] : produtos.map(({ codigo, produto }) => ({ codigo, produto })),
    });
    setOcupado(false);
    if (error) setErro(error.message); else aoSalvar(nome.trim());
  }

  return (
    <form onSubmit={salvar}>
      <div className="campos">
        <div><label className="rotulo" htmlFor="camp-nome">Nome da campanha</label>
          <input id="camp-nome" className="campo" value={nome} onChange={(e) => setNome(e.target.value)} required placeholder="Ex.: Compre 1 leve 3 iPhone 16" autoComplete="off" /></div>
        <div><label className="rotulo" htmlFor="camp-canal">Canal</label>
          <select id="camp-canal" className="campo" value={canal} onChange={(e) => setCanal(e.target.value)} required>
            <option value="" disabled>Escolha o canal</option>
            {opcoes.map((c) => <option key={c.nome} value={c.nome}>{c.nome}</option>)}</select>
          {fulfillment.length > 0 && <label className="marcacao"><input type="checkbox" checked={incluirFulfillment} onChange={(e) => setIncluirFulfillment(e.target.checked)} />
            Somar também {fulfillment.join(" e ")}</label>}</div>
        <div><label className="rotulo" htmlFor="camp-inicio">Início</label>
          <input id="camp-inicio" type="date" className="campo" value={inicio} onChange={(e) => setInicio(e.target.value)} required /></div>
        <div><label className="rotulo" htmlFor="camp-fim">Término (vazio = sem data para acabar)</label>
          <input id="camp-fim" type="date" className="campo" value={fim} min={inicio} onChange={(e) => setFim(e.target.value)} /></div>
        <div><label className="rotulo" htmlFor="camp-min">Mínimo de peças da campanha no pedido</label>
          <input id="camp-min" type="number" min={1} step={1} className="campo" value={minPecas} onChange={(e) => setMinPecas(e.target.value)} required aria-describedby="camp-min-dica" />
          <div id="camp-min-dica" className="cartao-sub" style={{ marginTop: 6 }}>No compre 1 leve 3, use 3. Em desconto comum, deixe 1.</div></div>
      </div>
      <div style={{ marginTop: 16 }}><label className="rotulo" htmlFor="camp-desc">O que foi feito na campanha</label>
        <textarea id="camp-desc" className="campo" rows={3} value={descricao} onChange={(e) => setDescricao(e.target.value)}
          placeholder="Ex.: desconto de Natal de 20%, banner na página inicial, entrou a linha Impactor Air" /></div>
      <label className="marcacao" style={{ margin: "16px 0" }}><input type="checkbox" checked={todos} onChange={(e) => setTodos(e.target.checked)} />
        A campanha vale para todos os produtos do canal</label>
      {!todos && <SeletorProdutos escolhidos={produtos} onChange={setProdutos} />}
      {erro && <div role="alert" className="aviso erro" style={{ marginTop: 16 }}>{erro}</div>}
      <div className="acoes" style={{ marginTop: 18 }}>
        <button className="botao primario" disabled={ocupado}>{ocupado ? "Salvando…" : "Salvar campanha"}</button>
        <button type="button" className="botao" onClick={aoCancelar}>Cancelar</button>
      </div>
    </form>
  );
}
