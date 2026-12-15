"use client";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { supabase } from "@/lib/supabase";

export default function Login() {
  const router = useRouter();
  const [modo, setModo] = useState<"entrar" | "cadastrar" | "esqueci">("entrar");
  const [email, setEmail] = useState("");
  const [senha, setSenha] = useState("");
  const [nome, setNome] = useState("");
  const [msg, setMsg] = useState<{ tipo: "erro" | "ok"; texto: string } | null>(null);
  const [ocupado, setOcupado] = useState(false);

  async function enviar(e: React.FormEvent) {
    e.preventDefault(); setOcupado(true); setMsg(null);
    try {
      if (modo === "entrar") {
        const { error } = await supabase.auth.signInWithPassword({ email, password: senha });
        if (error) throw error;
        router.replace("/painel");
      } else if (modo === "cadastrar") {
        const { error } = await supabase.auth.signUp({ email, password: senha, options: { data: { nome } } });
        if (error) throw error;
        setMsg({ tipo: "ok", texto: "Cadastro feito. Confirme seu e-mail e aguarde um administrador liberar o acesso." });
      } else {
        const { error } = await supabase.auth.resetPasswordForEmail(email, { redirectTo: window.location.origin + "/login" });
        if (error) throw error;
        setMsg({ tipo: "ok", texto: "Enviamos um link para redefinir a senha." });
      }
    } catch (err: unknown) {
      const t = err instanceof Error ? err.message : String(err);
      setMsg({ tipo: "erro", texto: t === "Invalid login credentials" ? "E-mail ou senha incorretos." : t });
    } finally { setOcupado(false); }
  }

  return (
    <div className="login">
      <form className="cartao" onSubmit={enviar}>
        <h1 className="titulo">Customic <b>E-commerce</b></h1>
        <div className="pontos"><i /><i /><i /></div>
        <p className="subtitulo" style={{ marginBottom: 24 }}>
          {modo === "entrar" ? "Entre com sua conta" : modo === "cadastrar" ? "Criar conta (precisa de liberação do admin)" : "Recuperar senha"}
        </p>
        {modo === "cadastrar" && (
          <div style={{ marginBottom: 14 }}><label className="rotulo">Nome</label>
            <input className="campo" value={nome} onChange={(e) => setNome(e.target.value)} required /></div>
        )}
        <div style={{ marginBottom: 14 }}><label className="rotulo">E-mail</label>
          <input className="campo" type="email" value={email} onChange={(e) => setEmail(e.target.value)} required autoComplete="email" /></div>
        {modo !== "esqueci" && (
          <div style={{ marginBottom: 20 }}><label className="rotulo">Senha</label>
            <input className="campo" type="password" value={senha} onChange={(e) => setSenha(e.target.value)} required minLength={6}
              autoComplete={modo === "entrar" ? "current-password" : "new-password"} /></div>
        )}
        {msg && <div className={`aviso ${msg.tipo}`} style={{ marginBottom: 16 }}>{msg.texto}</div>}
        <button className="botao primario" style={{ width: "100%", padding: 12 }} disabled={ocupado}>
          {ocupado ? "Aguarde…" : modo === "entrar" ? "Entrar" : modo === "cadastrar" ? "Criar conta" : "Enviar link"}
        </button>
        <div style={{ display: "flex", justifyContent: "space-between", marginTop: 18, fontSize: 13 }}>
          {modo !== "entrar" ? <a href="#" onClick={() => setModo("entrar")}>Voltar para o login</a> : (
            <><a href="#" onClick={() => setModo("esqueci")}>Esqueci a senha</a><a href="#" onClick={() => setModo("cadastrar")}>Criar conta</a></>
          )}
        </div>
      </form>
    </div>
  );
}
