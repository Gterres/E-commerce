"use client";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { supabase } from "@/lib/supabase";
import { useSessao } from "./Sessao";

const ITENS = [
  { href: "/painel", nome: "Vendas", ico: "▦", cor: "var(--azul)" },
  { href: "/campanhas", nome: "Campanhas", ico: "★", cor: "#5CC8D6" },
  { href: "/precos", nome: "Preços", ico: "$", cor: "var(--rosa)" },
  { href: "/abc", nome: "Curva ABC", ico: "A", cor: "#B58CF0" },
  { href: "/reposicao", nome: "Reposição", ico: "↻", cor: "var(--verde)" },
  { href: "/excesso", nome: "Excesso", ico: "▤", cor: "#F0786A" },
  { href: "/upload", nome: "Upload diário", ico: "⇪", cor: "var(--laranja)", editor: true },
  { href: "/usuarios", nome: "Usuários", ico: "☺", cor: "var(--roxo)", admin: true },
];
const PAPEL = { admin: "Administrador", editor: "Editor", visualizador: "Visualizador" };

export function Lateral() {
  const rota = usePathname();
  const { perfil, podeEditar, ehAdmin } = useSessao();
  return (
    <aside className="lateral">
      <div className="marca">Customic <b>E-commerce</b><div className="pontos"><i /><i /><i /></div></div>
      <nav className="menu">
        {ITENS.filter((i) => (!i.editor || podeEditar) && (!i.admin || ehAdmin)).map((i) => (
          <Link key={i.href} href={i.href} className={rota.startsWith(i.href) ? "ativo" : ""}>
            <span className="ico" style={{ background: i.cor }}>{i.ico}</span>{i.nome}
          </Link>
        ))}
      </nav>
      <div className="usuario">
        <strong>{perfil.nome || perfil.email}</strong>{perfil.principal ? "Adm principal" : PAPEL[perfil.papel]}
        <div style={{ marginTop: 10 }}><button className="botao" onClick={() => supabase.auth.signOut()}>Sair</button></div>
      </div>
    </aside>
  );
}
