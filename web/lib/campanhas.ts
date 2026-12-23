import { dataBR, isoDia } from "@/lib/format";

export type Canal = { nome: string; fulfillment: string[] };
export type Campanha = {
  id: number; nome: string; canal: string; incluir_fulfillment: boolean; inicio: string; fim: string | null;
  descricao: string | null; min_pecas: number; todos_produtos: boolean; produtos: number;
  faturamento: number; pedidos: number; unidades: number; gratis: number;
};
export type PainelCampanhas = { ultima_venda: string | null; canais: Canal[]; campanhas: Campanha[] };
export type ProdutoCampanha = { codigo: string; produto: string };
export type Detalhe = {
  produtos: (ProdutoCampanha & { unidades: number; faturamento: number })[];
  pedidos: { numero: number; serie: string; data: string; canal: string; cliente: string | null; uf: string | null; unidades: number; valor: number }[];
};

export type Situacao = "ativa" | "programada" | "encerrada";
export const SITUACOES: Record<Situacao, { nome: string; cor: string }> = {
  ativa: { nome: "Ativa", cor: "var(--verde)" },
  programada: { nome: "Programada", cor: "var(--azul)" },
  encerrada: { nome: "Encerrada", cor: "var(--texto-suave)" },
};
export function situacao(c: Pick<Campanha, "inicio" | "fim">, hoje = isoDia(new Date())): Situacao {
  if (c.inicio > hoje) return "programada";
  return c.fim && c.fim < hoje ? "encerrada" : "ativa";
}
export const periodo = (c: Pick<Campanha, "inicio" | "fim">) =>
  c.fim ? `${dataBR(c.inicio)} a ${dataBR(c.fim)}` : `desde ${dataBR(c.inicio)}, sem data para acabar`;
