"use client";
import { createContext, useContext, useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { supabase, type Perfil } from "@/lib/supabase";

type Ctx = { perfil: Perfil; podeEditar: boolean; ehAdmin: boolean };
const SessaoCtx = createContext<Ctx | null>(null);
export const useSessao = () => useContext(SessaoCtx)!;

export function ProvedorSessao({ children }: { children: React.ReactNode }) {
  const router = useRouter();
  const [perfil, setPerfil] = useState<Perfil | null>(null);
  const [estado, setEstado] = useState<"carregando" | "ok" | "inativo">("carregando");

  useEffect(() => {
    let vivo = true;
    async function carregar() {
      const { data } = await supabase.auth.getSession();
      if (!data.session) { router.replace("/login"); return; }
      const { data: p } = await supabase.from("perfis").select("*").eq("id", data.session.user.id).single();
      if (!vivo) return;
      if (!p || !p.ativo) { setPerfil(p as Perfil); setEstado("inativo"); return; }
      setPerfil(p as Perfil); setEstado("ok");
    }
    carregar();
    const { data: sub } = supabase.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") router.replace("/login"); });
    return () => { vivo = false; sub.subscription.unsubscribe(); };
  }, [router]);

  if (estado === "carregando") return <div className="login"><div className="vazio">Carregando…</div></div>;
  if (estado === "inativo")
    return (
      <div className="login"><div className="cartao">
        <h1 className="titulo">Acesso <b>pendente</b></h1><div className="pontos"><i /><i /><i /></div>
        <p className="subtitulo">Sua conta ({perfil?.email}) foi criada, mas ainda precisa ser liberada por um administrador.</p>
        <button className="botao" onClick={() => supabase.auth.signOut()}>Sair</button>
      </div></div>
    );

  const p = perfil!;
  return (
    <SessaoCtx.Provider value={{ perfil: p, podeEditar: p.papel !== "visualizador", ehAdmin: p.papel === "admin" }}>
      {children}
    </SessaoCtx.Provider>
  );
}
