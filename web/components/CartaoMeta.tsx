import { Anel } from "@/components/Anel";
import { Cartao } from "@/components/Cartao";
import { moeda, pct } from "@/lib/format";
import { ritmo, type MetaCanal } from "@/lib/metas";

export function CartaoMeta({ c, diasRestantes }: { c: MetaCanal; diasRestantes: number }) {
  const { meta, realizado, projecao } = c;
  const aberto = diasRestantes > 0;
  const r = meta === null ? null : ritmo(meta, realizado, projecao, aberto);
  const falta = (meta ?? 0) - realizado;
  return (
    <Cartao classe="c4" expansivel={false} titulo={c.canal} sub={c.inclui.length ? `Inclui ${c.inclui.join(" e ")}` : undefined}>
      <div style={{ display: "flex", alignItems: "center", gap: 18 }}>
        {meta !== null && r && <Anel valor={(realizado / meta) * 100} cor={r.cor} texto={pct(Math.floor((realizado / meta) * 100))} />}
        <div>
          <div className="kpi-rotulo">Vendido no mês</div>
          <div style={{ fontWeight: 700, fontSize: 20, marginTop: 4 }}>{moeda(realizado)}</div>
          <div className="cartao-sub">{meta === null ? "Sem meta neste mês" : `de ${moeda(meta)}`}</div>
        </div>
      </div>
      <dl className="meta-linhas">
        {meta !== null && r && <div><dt>Situação</dt><dd><i style={{ background: r.cor }} />{r.nome}</dd></div>}
        {meta !== null && <div><dt>{falta > 0 ? (aberto ? "Falta vender" : "Faltou") : "Passou da meta em"}</dt><dd>{moeda(Math.abs(falta))}</dd></div>}
        {meta !== null && falta > 0 && aberto && projecao !== null && <div><dt>Por dia até o fim do mês</dt><dd>{moeda(falta / diasRestantes)}</dd></div>}
        {aberto && projecao !== null && <div><dt>Projeção de fechamento</dt><dd>{moeda(projecao)}{meta !== null && ` (${pct(Math.floor((projecao / meta) * 100))})`}</dd></div>}
      </dl>
    </Cartao>
  );
}
