"use client";
import { useEffect, useState } from "react";
import { supabase, type Perfil, type Papel } from "@/lib/supabase";
import { Titulo } from "@/components/Titulo";
import { Cartao } from "@/components/Cartao";
import { NovoUsuario } from "@/components/NovoUsuario";
import { useSessao } from "@/components/Sessao";

const PAPEIS: { v: Papel; nome: string; desc: string; cor: string }[] = [
  { v: "admin", nome: "Administrador", desc: "Tudo, inclusive usuários", cor: "var(--roxo)" },
  { v: "editor", nome: "Editor", desc: "Sobe planilhas e altera dados", cor: "var(--azul)" },
  { v: "visualizador", nome: "Visualizador", desc: "Só consulta", cor: "var(--verde)" },
];

export default function Usuarios() {
  const { ehAdmin, perfil: eu } = useSessao();
  const [lista, setLista] = useState<(Perfil & { criado_em: string })[]>([]);
  const [msg, setMsg] = useState<{ tipo: "ok" | "erro"; t: string } | null>(null);

  async function carregar() {
    const { data } = await supabase.from("perfis").select("*").order("criado_em");
    setLista((data as (Perfil & { criado_em: string })[]) || []);
  }
  useEffect(() => { carregar(); }, []);

  async function salvar(p: Perfil, papel: Papel, ativo: boolean) {
    const { error } = await supabase.rpc("definir_papel", { p_usuario: p.id, p_papel: papel, p_ativo: ativo });
    setMsg(error ? { tipo: "erro", t: error.message } : { tipo: "ok", t: `${p.email} atualizado.` });
    carregar();
  }

  if (!ehAdmin) return <div className="vazio">Apenas administradores.</div>;
  const pendentes = lista.filter((p) => !p.ativo);

  return (
    <>
      <div className="topo"><Titulo leve="Gestão de" forte="Usuários" sub="Crie o login da pessoa aqui, já liberado. Quem se cadastra sozinho em “Criar conta” entra bloqueado até você liberar." /></div>
      {msg && <div className={`aviso ${msg.tipo}`} style={{ marginBottom: 20 }}>{msg.t}</div>}
      <div className="grade">
        {PAPEIS.map((p) => (
          <Cartao key={p.v} classe="c4" expansivel={false}>
            <div style={{ display: "flex", alignItems: "center", gap: 14 }}>
              <span className="kpi-ico" style={{ background: p.cor }}>{lista.filter((u) => u.ativo && u.papel === p.v).length}</span>
              <div><div style={{ fontWeight: 700 }}>{p.nome}</div><div className="cartao-sub">{p.desc}</div></div>
            </div>
          </Cartao>
        ))}
        <Cartao classe="c12" titulo="Novo usuário" sub="A pessoa já pode entrar com o e-mail e a senha que você definir" expansivel={false}>
          <NovoUsuario papeis={PAPEIS} aoCriar={carregar} />
        </Cartao>
        <Cartao classe="c12" titulo="Contas" sub={pendentes.length ? `${pendentes.length} aguardando liberação` : "Todas liberadas"} expansivel={false}>
          <table className="tabela">
            <thead><tr><th>Nome</th><th>E-mail</th><th>Papel</th><th>Acesso</th><th>Criado em</th></tr></thead>
            <tbody>{lista.map((u) => (
              <tr key={u.id}>
                <td>{u.nome}</td><td>{u.email}</td>
                <td><select className="campo" style={{ width: 170, padding: "7px 10px" }} value={u.papel} disabled={u.id === eu.id}
                  onChange={(e) => salvar(u, e.target.value as Papel, u.ativo)}>
                  {PAPEIS.map((p) => <option key={p.v} value={p.v}>{p.nome}</option>)}</select></td>
                <td>{u.id === eu.id ? <span className="cartao-sub">Você</span> : (
                  <button className={`botao ${u.ativo ? "" : "primario"}`} onClick={() => salvar(u, u.papel, !u.ativo)}>{u.ativo ? "Bloquear" : "Liberar acesso"}</button>)}</td>
                <td className="cartao-sub">{new Date(u.criado_em).toLocaleDateString("pt-BR")}</td>
              </tr>
            ))}</tbody>
          </table>
        </Cartao>
      </div>
    </>
  );
}
