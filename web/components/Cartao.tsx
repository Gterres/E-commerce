"use client";
import { useState } from "react";

/** Cartão base: título, subtítulo, ações e botão de expandir para largura total. */
export function Cartao({
  titulo, sub, acoes, classe = "c6", children, expansivel = true, onClick, selecionado,
}: {
  titulo?: React.ReactNode; sub?: React.ReactNode; acoes?: React.ReactNode; classe?: string;
  children: React.ReactNode; expansivel?: boolean; onClick?: () => void; selecionado?: boolean;
}) {
  const [grande, setGrande] = useState(false);
  return (
    <section
      className={`cartao ${classe} ${grande ? "expandido" : ""} ${onClick ? "clicavel" : ""} ${selecionado ? "selecionado" : ""}`}
      onClick={onClick}
    >
      {(titulo || acoes || expansivel) && (
        <div className="cartao-cab">
          <div>
            {titulo && <div className="cartao-titulo">{titulo}</div>}
            {sub && <div className="cartao-sub">{sub}</div>}
          </div>
          <div className="acoes" onClick={(e) => e.stopPropagation()}>
            {acoes}
            {expansivel && (
              <button className="botao" title={grande ? "Reduzir" : "Expandir"} onClick={() => setGrande(!grande)}>
                {grande ? "⤡" : "⤢"}
              </button>
            )}
          </div>
        </div>
      )}
      {children}
    </section>
  );
}

export function Alternar<T extends string>({ opcoes, valor, onChange }: { opcoes: { v: T; nome: string }[]; valor: T; onChange: (v: T) => void }) {
  return (
    <div className="acoes">
      {opcoes.map((o) => (
        <button key={o.v} className={`botao ${valor === o.v ? "ativo" : ""}`} onClick={() => onChange(o.v)}>{o.nome}</button>
      ))}
    </div>
  );
}
