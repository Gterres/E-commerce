"use client";
import { useEffect, useRef, useState } from "react";

/** Botão "Colunas" com a lista de colunas da tabela para mostrar ou esconder. */
export function SeletorColunas<T extends string>({ colunas, ocultas, onChange, onPadrao }: {
  colunas: { id: T; nome: string; fixa?: boolean }[]; ocultas: T[]; onChange: (ocultas: T[]) => void; onPadrao: () => void;
}) {
  const [aberto, setAberto] = useState(false);
  const caixa = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!aberto) return;
    const fora = (e: PointerEvent) => { if (!caixa.current?.contains(e.target as Node)) setAberto(false); };
    const tecla = (e: KeyboardEvent) => { if (e.key === "Escape") setAberto(false); };
    document.addEventListener("pointerdown", fora);
    document.addEventListener("keydown", tecla);
    return () => { document.removeEventListener("pointerdown", fora); document.removeEventListener("keydown", tecla); };
  }, [aberto]);

  return (
    <div className="colunas" ref={caixa}>
      <button className={`botao ${aberto ? "ativo" : ""}`} aria-expanded={aberto} onClick={() => setAberto(!aberto)}>
        Colunas ({colunas.length - ocultas.length}/{colunas.length})</button>
      {aberto && (
        <div className="colunas-lista" role="group" aria-label="Colunas visíveis">
          {colunas.map((c) => (
            <label key={c.id}>
              <input type="checkbox" checked={!ocultas.includes(c.id)} disabled={c.fixa}
                onChange={(e) => onChange(e.target.checked ? ocultas.filter((o) => o !== c.id) : [...ocultas, c.id])} />
              {c.nome}
            </label>
          ))}
          <button className="botao" onClick={onPadrao}>Restaurar padrão</button>
        </div>
      )}
    </div>
  );
}
