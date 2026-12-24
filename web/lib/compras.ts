export type Situacao = "Comprar" | "Transferir" | "Fora da planilha do Bling" | "Com saldo";
export type ProdutoCompra = {
  codigo: string; produto: string; campeao: boolean; situacao: Situacao; saldo_bling: number | null; saldo_microvix: number;
  vendas_90d: number; vendas_30d: number; ultima_venda: string; data_bling: string; data_microvix: string | null;
};
export type Alerta = "comprar" | "acabando" | "transferir" | "fora";

/** Peças que faltam para o saldo dos dois estoques cobrir `dias` de venda, na média dos últimos 90 dias. */
export function quantidadeComprar(p: Pick<ProdutoCompra, "vendas_90d" | "saldo_bling" | "saldo_microvix">, dias: number) {
  const falta = (Number(p.vendas_90d) * dias) / 90 - Number(p.saldo_bling ?? 0) - Number(p.saldo_microvix);
  return Math.max(0, Math.ceil(falta));
}

/** Cada produto cai em um alerta só; null = tem saldo para os dias escolhidos. */
export function alertaDe(p: ProdutoCompra, dias: number): Alerta | null {
  if (p.situacao === "Comprar") return "comprar";
  if (p.situacao === "Transferir") return "transferir";
  if (p.situacao === "Fora da planilha do Bling") return "fora";
  return quantidadeComprar(p, dias) > 0 ? "acabando" : null;
}
