import { lerCsvBling } from "@/lib/parsers";

export type Taxa = "comissao_pct" | "taxa_peca" | "frete_pct" | "frete_pedido" | "imposto_pct" | "anuncios_pct";
export type CanalLucro = Record<Taxa, number | null> & {
  canal: string; faturamento: number; pedidos: number; unidades: number; produtos_sem_custo: number;
  resultado: { custo: number; comissao: number; frete: number; imposto: number; anuncios: number; lucro: number } | null;
};
export type ProdutoLucro = {
  codigo: string; produto: string | null; unidades: number; faturamento: number;
  custo_bling: number | null; custo: number | null; lucro: number | null;
};
export type PainelLucro = { liberado: boolean; ultima_venda: string | null; canais: CanalLucro[]; produtos: ProdutoLucro[] };

export const TAXAS: { id: Taxa; nome: string; dica: string }[] = [
  { id: "comissao_pct", nome: "Comissão (%)", dica: "Percentual do canal sobre a venda, sem contar o frete" },
  { id: "taxa_peca", nome: "Taxa por peça (R$)", dica: "Valor fixo que o canal cobra por peça vendida" },
  { id: "frete_pct", nome: "Frete (%)", dica: "Frete médio que vocês pagam, em % da venda sem o frete cobrado do cliente. Use este ou o frete por pedido" },
  { id: "frete_pedido", nome: "Frete por pedido (R$)", dica: "Frete médio que vocês pagam em cada pedido. Use este ou o frete em %; com os dois, eles se somam" },
  { id: "imposto_pct", nome: "Imposto (%)", dica: "Percentual sobre a venda total" },
  { id: "anuncios_pct", nome: "Anúncios (%)", dica: "Gasto com anúncios em relação à venda total do canal" },
];

/** Valor digitado ("12,50", "R$ 1.234,50", "12.5") em número com 2 casas. Vazio = null; inválido ou negativo = undefined. */
export function lerValor(texto: string): number | null | undefined {
  const t = texto.replace(/R\$|%|\s/g, "");
  if (!t) return null;
  const milhar = /^\d{1,3}(\.\d{3})+$/.test(t);
  const n = t.includes(",") || milhar ? t.replace(/\./g, "").replace(",", ".") : t;
  return /^\d+(\.\d+)?$/.test(n) ? Math.round(Number(n) * 100) / 100 : undefined;
}
export const mostrarValor = (v: number | null) => (v == null ? "" : String(v).replace(".", ","));

/** Os dois jeitos de informar o frete: preencher um dispensa o outro. */
export const outroFrete = (id: Taxa): Taxa | null => (id === "frete_pct" ? "frete_pedido" : id === "frete_pedido" ? "frete_pct" : null);
const falta = (c: CanalLucro, id: Taxa) => { const outro = outroFrete(id); return c[id] == null && (!outro || c[outro] == null); };
export const semTaxas = (c: CanalLucro) => TAXAS.filter((t) => falta(c, t.id));

/** O que falta para liberar, pelo que vendeu no período. */
export function pendencias(d: PainelLucro) {
  const fat = d.produtos.reduce((s, p) => s + Number(p.faturamento), 0);
  const comCusto = d.produtos.filter((p) => p.custo != null);
  return {
    produtos: d.produtos.length, comCusto: comCusto.length,
    vendaComCusto: fat ? (comCusto.reduce((s, p) => s + Number(p.faturamento), 0) / fat) * 100 : 0,
    canais: d.canais.length, comTaxas: d.canais.filter((c) => !semTaxas(c).length).length,
  };
}

const COL_CODIGO = "Código", COL_CUSTO = "Custo completo";

export function csvCustos(produtos: ProdutoLucro[]): string {
  const linhas = [[COL_CODIGO, "Produto", "Peças", "Custo no Bling", COL_CUSTO],
    ...produtos.map((p) => [p.codigo, p.produto ?? "", mostrarValor(p.unidades), mostrarValor(p.custo_bling), mostrarValor(p.custo)])];
  return "\uFEFF" + linhas.map((l) => l.map((c) => `"${c.replace(/"/g, '""')}"`).join(";")).join("\r\n");
}

/** Lê a planilha de custos preenchida. Linhas sem custo são ignoradas, para não apagar o que já existe. */
export function lerCsvCustos(texto: string): { custos: Record<string, string>; invalidos: string[] } {
  const linhas = lerCsvBling(texto);
  if (!linhas.length || !(COL_CODIGO in linhas[0]) || !(COL_CUSTO in linhas[0])) throw new Error("colunas");
  const custos: Record<string, string> = {}, invalidos: string[] = [];
  for (const l of linhas) {
    const codigo = (l[COL_CODIGO] ?? "").trim(), v = lerValor(l[COL_CUSTO] ?? "");
    if (v === undefined) invalidos.push(codigo);
    else if (v !== null) custos[codigo] = mostrarValor(v);
  }
  return { custos, invalidos };
}
