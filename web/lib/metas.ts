export type MetaCanal = {
  canal: string; inclui: string[]; meta: number | null; realizado: number;
  projecao: number | null; // null em mês que ainda não começou
  mes_anterior: number; ano_anterior: number;
};
export type PainelMetas = { mes: string; mes_atual: string; ultima_venda: string | null; dias_restantes: number; canais: MetaCanal[] };

const MESES = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"];
export const nomeMes = (iso: string) => `${MESES[Number(iso.slice(5, 7)) - 1]} de ${iso.slice(0, 4)}`;
export const mesCurto = (iso: string) => `${MESES[Number(iso.slice(5, 7)) - 1].slice(0, 3)}/${iso.slice(2, 4)}`;
export function somaMeses(iso: string, n: number) {
  const d = new Date(Date.UTC(Number(iso.slice(0, 4)), Number(iso.slice(5, 7)) - 1 + n, 1));
  return d.toISOString().slice(0, 10);
}

/** Lê um valor digitado em reais ("150.000", "150000,50"). Vazio = null; o que não é valor = NaN. */
export function lerValor(t: string): number | null {
  const s = t.replace(/R\$|\s/g, "");
  if (!s) return null;
  if (!/^(\d+|\d{1,3}(\.\d{3})+)(,\d{1,2})?$/.test(s)) return NaN;
  return Number(s.replace(/\./g, "").replace(",", "."));
}

export type Ritmo = { nome: string; cor: string };
/** Situação da meta: em mês aberto olha a projeção; em mês fechado, o resultado. */
export function ritmo(meta: number, realizado: number, projecao: number | null, aberto: boolean): Ritmo {
  if (realizado >= meta) return { nome: "Meta batida", cor: "var(--verde)" };
  if (projecao === null) return { nome: "Ainda não começou", cor: "var(--azul)" };
  if (!aberto) return { nome: "Meta não atingida", cor: "var(--rosa)" };
  if (projecao >= meta) return { nome: "No ritmo da meta", cor: "var(--verde)" };
  return projecao >= meta * 0.9 ? { nome: "Perto da meta", cor: "var(--laranja)" } : { nome: "Abaixo da meta", cor: "var(--rosa)" };
}
