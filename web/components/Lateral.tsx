"use client";
import { useEffect, useState } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { supabase } from "@/lib/supabase";
import { useSessao } from "./Sessao";

const ITENS = [
  { href: "/painel", nome: "Vendas", ico: "▦", cor: "var(--azul)" },
  { href: "/metas", nome: "Metas", ico: "◎", cor: "#5B7BE0" },
  { href: "/lucro", nome: "Lucro", ico: "%", cor: "#13926F" },
  { href: "/campanhas", nome: "Campanhas", ico: "★", cor: "#5CC8D6" },
  { href: "/precos", nome: "Preços", ico: "$", cor: "var(--rosa)" },
  { href: "/abc", nome: "Curva ABC", ico: "A", cor: "#9AA5B8" },
  { href: "/reposicao", nome: "Reposição", ico: "↻", cor: "var(--verde)" },
  { href: "/compras", nome: "Compras", ico: "✓", cor: "#B58CF0" },
  { href: "/excesso", nome: "Excesso", ico: "▤", cor: "#F0786A" },
  { href: "/upload", nome: "Upload diário", ico: "⇪", cor: "var(--laranja)", editor: true },
  { href: "/usuarios", nome: "Usuários", ico: "☺", cor: "var(--roxo)", admin: true },
];
const PAPEL = { admin: "Administrador", editor: "Editor", visualizador: "Visualizador" };

export function Lateral() {
  const rota = usePathname();
  const { perfil, podeEditar, ehAdmin } = useSessao();
  const [aComprar, setAComprar] = useState(0);
  // Campeões de venda sem saldo no Bling nem no Microvix; confere de novo a cada tela, para acompanhar o upload do dia
  useEffect(() => {
    supabase.from("v_lista_compra").select("codigo", { count: "exact", head: true }).eq("campeao", true).eq("situacao", "Comprar")
      .then(({ count, error }) => { if (!error) setAComprar(count ?? 0); });
  }, [rota]);
  return (
    <aside className="lateral">
      <div className="marca">Customic <b>E-commerce</b><div className="pontos"><i /><i /><i /></div></div>
      <nav className="menu">
        {ITENS.filter((i) => (!i.editor || podeEditar) && (!i.admin || ehAdmin)).map((i) => (
          <Link key={i.href} href={i.href} className={rota.startsWith(i.href) ? "ativo" : ""}>
            <span className="ico" style={{ background: i.cor }}>{i.ico}</span>{i.nome}
            {i.href === "/compras" && aComprar > 0 && <span className="alerta-menu" title="Campeões de venda sem estoque no Bling e no Microvix"
              aria-label={`${aComprar} campeões de venda sem estoque`}>{aComprar}</span>}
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
