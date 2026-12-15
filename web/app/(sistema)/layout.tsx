"use client";
import { ProvedorSessao } from "@/components/Sessao";
import { Lateral } from "@/components/Lateral";

export default function LayoutSistema({ children }: { children: React.ReactNode }) {
  return (
    <ProvedorSessao>
      <div className="app">
        <Lateral />
        <main className="conteudo">{children}</main>
      </div>
    </ProvedorSessao>
  );
}
