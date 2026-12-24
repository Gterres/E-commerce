import { isoDia, diaBR } from "@/lib/format";

export type Onda = { id: number; nome: string; faixa: string };
export type ProdutoExcesso = {
  codigo: string; produto: string | null; onda: number; retirado_em: string | null; estoque: number;
  unidades: number; faturamento: number; ultima_venda: string | null;
};
export type VendaDia = { dia: string; onda: number; unidades: number; faturamento: number };
export type PainelExcesso = {
  ultima_venda: string | null; data_estoque: string | null; ondas: Onda[]; produtos: ProdutoExcesso[]; por_dia: VendaDia[];
};
export type Grupo = "dia" | "semana" | "mes";
export type Ponto = { chave: string; nome: string; unidades: number; faturamento: number };

const MESES = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"];

export function totais(produtos: Pick<ProdutoExcesso, "unidades" | "faturamento">[]) {
  const unidades = produtos.reduce((s, p) => s + Number(p.unidades), 0);
  const faturamento = produtos.reduce((s, p) => s + Number(p.faturamento), 0);
  return { unidades, faturamento, medio: unidades ? faturamento / unidades : 0, venderam: produtos.filter((p) => Number(p.unidades) > 0).length, produtos: produtos.length };
}

export function grupoDoPeriodo(inicio: string, fim: string): Grupo {
  const dias = (Date.parse(fim) - Date.parse(inicio)) / 86400000 + 1;
  return dias <= 31 ? "dia" : dias <= 125 ? "semana" : "mes";
}

/** Soma por dia, semana ou mês, com zero onde não vendeu. A semana é a da planilha: dias 1 a 7, 8 a 14, 15 a 21, 22 a 28 e 29 em diante. */
export function serieVendas(porDia: VendaDia[], inicio: string, fim: string, grupo: Grupo): Ponto[] {
  const pontos = new Map<string, Ponto & { de: string; ate: string }>();
  const semana = (d: string) => Math.floor((Number(d.slice(8, 10)) - 1) / 7);
  const chave = (d: string) => (grupo === "dia" ? d : grupo === "mes" ? d.slice(0, 7) : `${d.slice(0, 7)}-${semana(d)}`);
  const [a, m, d] = inicio.split("-").map(Number);
  for (const dt = new Date(a, m - 1, d); isoDia(dt) <= fim; dt.setDate(dt.getDate() + 1)) {
    const dia = isoDia(dt), k = chave(dia), p = pontos.get(k);
    if (p) p.ate = dia; else pontos.set(k, { chave: k, nome: "", de: dia, ate: dia, unidades: 0, faturamento: 0 });
  }
  for (const v of porDia) {
    const p = pontos.get(chave(v.dia));
    if (p) { p.unidades += Number(v.unidades); p.faturamento += Number(v.faturamento); }
  }
  return [...pontos.values()].map(({ de, ate, ...p }) => ({
    ...p, nome: grupo === "mes" ? `${MESES[Number(de.slice(5, 7)) - 1]}/${de.slice(2, 4)}` : de === ate ? diaBR(de) : `${de.slice(8, 10)} a ${diaBR(ate)}`,
  }));
}
