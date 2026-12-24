export type Classe = "A" | "B" | "C";
export type Criterio = "faturamento" | "unidades";
export type ProdutoAbc = {
  codigo: string; produto: string | null; unidades: number; faturamento: number; posicao: number; participacao: number; acumulado: number;
  classe: Classe; saldo_bling: number | null; saldo_microvix: number; venda_dia: number;
};
export type PainelAbc = {
  ultima_venda: string | null; data_bling: string | null; data_microvix: string | null;
  canais: { nome: string; estoque_proprio: boolean }[]; produtos: ProdutoAbc[];
};
export type LinhaAbc = ProdutoAbc & { dias_bling: number | null; dias_total: number | null };

/** Quantos dias o saldo dura no ritmo atual. Nulo = sem saldo informado ou sem venda para medir o ritmo. */
export function diasDeEstoque(saldo: number | null, vendaDia: number): number | null {
  if (saldo === null || !(vendaDia > 0)) return null;
  return Math.floor(Math.max(0, saldo) / vendaDia + 1e-3); // a folga cobre o arredondamento da média que vem do banco
}

export function comDias(p: ProdutoAbc): LinhaAbc {
  const bling = p.saldo_bling === null ? null : Number(p.saldo_bling), venda = Number(p.venda_dia);
  return { ...p, dias_bling: diasDeEstoque(bling, venda), dias_total: diasDeEstoque(bling === null ? null : Math.max(0, bling) + Number(p.saldo_microvix), venda) };
}

const zeradoBling = (p: LinhaAbc) => p.saldo_bling !== null && Number(p.saldo_bling) <= 0;
const zeradoTudo = (p: LinhaAbc) => zeradoBling(p) && Number(p.saldo_microvix) <= 0;
export const ALERTA_DIAS = 30;
export const FILTROS_ESTOQUE = {
  todos: { nome: "Todo o estoque", vale: () => true },
  zerado: { nome: "Zerado no Bling", vale: zeradoBling },
  acabando: { nome: `Bling acaba em até ${ALERTA_DIAS} dias`, vale: (p: LinhaAbc) => !zeradoBling(p) && p.dias_bling !== null && p.dias_bling <= ALERTA_DIAS },
  sem_nada: { nome: "Sem saldo no Bling e no Microvix", vale: zeradoTudo },
  acabando_tudo: { nome: `Bling + Microvix acaba em até ${ALERTA_DIAS} dias`, vale: (p: LinhaAbc) => !zeradoTudo(p) && p.dias_total !== null && p.dias_total <= ALERTA_DIAS },
} satisfies Record<string, { nome: string; vale: (p: LinhaAbc) => boolean }>;
export type FiltroEstoque = keyof typeof FILTROS_ESTOQUE;

export function resumoDaClasse(produtos: LinhaAbc[], classe: Classe) {
  const q = produtos.filter((p) => p.classe === classe);
  return {
    produtos: q.length, faturamento: q.reduce((s, p) => s + Number(p.faturamento), 0), unidades: q.reduce((s, p) => s + Number(p.unidades), 0),
    participacao: q.reduce((s, p) => s + Number(p.participacao), 0), zerados: q.filter(zeradoBling).length, semNada: q.filter(zeradoTudo).length,
  };
}
