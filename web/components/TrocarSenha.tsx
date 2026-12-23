"use client";
import { useState } from "react";
import { FunctionsHttpError } from "@supabase/supabase-js";
import { supabase, type Perfil } from "@/lib/supabase";
import { SENHA_MINIMA, gerarSenha, textoAcesso } from "@/lib/senha";

export function TrocarSenha({ usuario, aoFechar }: { usuario: Perfil; aoFechar: () => void }) {
  const [senha, setSenha] = useState("");
  const [ocupado, setOcupado] = useState(false);
  const [erro, setErro] = useState("");
  const [trocada, setTrocada] = useState("");
  const [copiado, setCopiado] = useState(false);

  async function trocar(e: React.FormEvent) {
    e.preventDefault(); setOcupado(true); setErro("");
    try {
      const { error } = await supabase.functions.invoke("alterar-senha", { body: { usuario: usuario.id, senha } });
      if (error) {
        const corpo = error instanceof FunctionsHttpError ? await error.context.json().catch(() => null) : null;
        setErro(corpo?.erro || "Não foi possível trocar a senha. Confira sua conexão e tente de novo.");
      } else setTrocada(senha);
    } finally { setOcupado(false); }
  }

  async function copiar() {
    try { await navigator.clipboard.writeText(textoAcesso(usuario.email, trocada)); setCopiado(true); }
    catch { setErro("O navegador não deixou copiar. Selecione a senha acima."); }
  }

  const campo = `senha-${usuario.id}`;
  return (
    <div style={{ padding: "8px 0" }}>
      {trocada ? (
        <div role="status" className="aviso ok" style={{ display: "flex", alignItems: "center", gap: 14, flexWrap: "wrap" }}>
          <span>Senha de <b>{usuario.nome || usuario.email}</b> trocada para <b>{trocada}</b><br />Anote agora, ela não aparece de novo.</span>
          <button type="button" className="botao" onClick={copiar}>{copiado ? "Copiado" : "Copiar acesso"}</button>
          <button type="button" className="botao" onClick={aoFechar}>Fechar</button>
        </div>
      ) : (
        <form onSubmit={trocar}>
          <label className="rotulo" htmlFor={campo}>Nova senha de {usuario.nome || usuario.email} (mínimo {SENHA_MINIMA} caracteres)</label>
          <div style={{ display: "flex", gap: 10, flexWrap: "wrap" }}>
            <input id={campo} className="campo" style={{ width: 240 }} value={senha} onChange={(e) => setSenha(e.target.value)} required
              minLength={SENHA_MINIMA} autoFocus autoComplete="off" autoCapitalize="none" spellCheck={false} />
            <button type="button" className="botao" onClick={() => setSenha(gerarSenha())}>Gerar</button>
            <button className="botao primario" disabled={ocupado}>{ocupado ? "Salvando…" : "Salvar senha"}</button>
            <button type="button" className="botao" onClick={aoFechar}>Cancelar</button>
          </div>
        </form>
      )}
      {erro && <div role="alert" className="aviso erro" style={{ marginTop: 12 }}>{erro}</div>}
    </div>
  );
}
