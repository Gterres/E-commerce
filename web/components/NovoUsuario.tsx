"use client";
import { useState } from "react";
import { FunctionsHttpError } from "@supabase/supabase-js";
import { supabase, type Papel } from "@/lib/supabase";

const SENHA_MINIMA = 8;

/** Senha aleatória sem caracteres que se confundem (0/O, 1/l/I). */
function gerarSenha() {
  const letras = "abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  const limite = 256 - (256 % letras.length);
  let senha = "";
  while (senha.length < 12) {
    const [n] = crypto.getRandomValues(new Uint8Array(1));
    if (n < limite) senha += letras[n % letras.length];
  }
  return senha;
}

export function NovoUsuario({ papeis, aoCriar }: { papeis: { v: Papel; nome: string; desc: string }[]; aoCriar: () => void }) {
  const [nome, setNome] = useState("");
  const [email, setEmail] = useState("");
  const [senha, setSenha] = useState("");
  const [papel, setPapel] = useState<Papel>("visualizador");
  const [ocupado, setOcupado] = useState(false);
  const [erro, setErro] = useState("");
  const [criado, setCriado] = useState<{ email: string; senha: string } | null>(null);
  const [copiado, setCopiado] = useState(false);

  async function criar(e: React.FormEvent) {
    e.preventDefault(); setOcupado(true); setErro(""); setCriado(null); setCopiado(false);
    try {
      const { data, error } = await supabase.functions.invoke("criar-usuario", { body: { nome, email, senha, papel } });
      if (error) {
        const corpo = error instanceof FunctionsHttpError ? await error.context.json().catch(() => null) : null;
        setErro(corpo?.erro || "Não foi possível criar o login. Confira sua conexão e tente de novo.");
      } else {
        setCriado({ email: data.email, senha });
        setNome(""); setEmail(""); setSenha(""); setPapel("visualizador");
      }
      aoCriar();
    } finally { setOcupado(false); }
  }

  async function copiar() {
    if (!criado) return;
    try {
      await navigator.clipboard.writeText(`Acesso ao sistema: ${window.location.origin}/login\nE-mail: ${criado.email}\nSenha: ${criado.senha}`);
      setCopiado(true);
    } catch { setErro("O navegador não deixou copiar. Selecione o e-mail e a senha acima."); }
  }

  return (
    <form onSubmit={criar}>
      <div className="campos">
        <div><label className="rotulo" htmlFor="novo-nome">Nome</label>
          <input id="novo-nome" className="campo" value={nome} onChange={(e) => setNome(e.target.value)} required autoComplete="off" /></div>
        <div><label className="rotulo" htmlFor="novo-email">E-mail</label>
          <input id="novo-email" className="campo" type="email" value={email} onChange={(e) => setEmail(e.target.value)} required autoComplete="off" /></div>
        <div><label className="rotulo" htmlFor="novo-senha">Senha (mínimo {SENHA_MINIMA} caracteres)</label>
          <div style={{ display: "flex", gap: 8 }}>
            <input id="novo-senha" className="campo" value={senha} onChange={(e) => setSenha(e.target.value)} required minLength={SENHA_MINIMA}
              autoComplete="off" autoCapitalize="none" spellCheck={false} />
            <button type="button" className="botao" onClick={() => setSenha(gerarSenha())}>Gerar</button>
          </div></div>
        <div><label className="rotulo" htmlFor="novo-papel">Nível de acesso</label>
          <select id="novo-papel" className="campo" value={papel} onChange={(e) => setPapel(e.target.value as Papel)}>
            {papeis.map((p) => <option key={p.v} value={p.v}>{p.nome}: {p.desc.toLowerCase()}</option>)}</select></div>
      </div>
      <button className="botao primario" style={{ marginTop: 18 }} disabled={ocupado}>{ocupado ? "Criando…" : "Criar login"}</button>
      {erro && <div role="alert" className="aviso erro" style={{ marginTop: 16 }}>{erro}</div>}
      {criado && (
        <div role="status" className="aviso ok" style={{ marginTop: 16, display: "flex", alignItems: "center", gap: 14, flexWrap: "wrap" }}>
          <span>Login criado e liberado. E-mail: <b>{criado.email}</b> · Senha: <b>{criado.senha}</b><br />Anote a senha agora, ela não aparece de novo.</span>
          <button type="button" className="botao" onClick={copiar}>{copiado ? "Copiado" : "Copiar acesso"}</button>
        </div>
      )}
    </form>
  );
}
