/** Contas da tela Preços, separadas da tela para poderem ser testadas. */
export type Venda = {
  numero: number; serie: string; data_emissao: string; canal: string; uf: string | null; descricao: string | null;
  quantidade: number; valor_total: number; ipi: number; frete: number; desconto: number;
};
export type VendaPreco = Venda & {
  /** Preço por unidade antes do desconto, com IPI (o valor do anúncio). */
  tabela: number;
  /** Preço por unidade que o cliente pagou: com IPI e desconto, sem frete. */
  preco: number;
  /** Variação em % contra a venda anterior no mesmo canal; null na primeira. */
  variacao: number | null;
};
/** `precos` traz todos os valores juntados na faixa (diferenças de centavos). */
export type FaixaPreco = { preco: number; precos: number[]; unidades: number; vendas: number; ultima: string };

/** Abaixo disto é brinde ou troca com valor simbólico (R$ 0,01, R$ 1,00): aparece na lista, mas fica fora das contas. */
export const PRECO_MINIMO = 2;
/** O IPI arredondado separa o mesmo preço em R$ 27,00 e R$ 27,01; até esta diferença conta como um preço só. */
const TOLERANCIA = 0.02;
export const contaPreco = (v: { preco: number }) => v.preco >= PRECO_MINIMO;

const centavos = (v: number) => Math.round((v + Number.EPSILON) * 100) / 100;

/** Recebe as vendas em qualquer ordem e devolve da mais recente para a mais antiga. */
export function calcularPrecos(vendas: Venda[]): VendaPreco[] {
  const anterior = new Map<string, number>();
  return [...vendas]
    .filter((v) => Number(v.quantidade) > 0)
    .sort((a, b) => a.data_emissao.localeCompare(b.data_emissao) || a.numero - b.numero)
    .map((v) => {
      const cheio = Number(v.valor_total) + Number(v.ipi);
      const preco = centavos((cheio - Number(v.desconto)) / Number(v.quantidade));
      const antes = anterior.get(v.canal);
      if (contaPreco({ preco })) anterior.set(v.canal, preco);
      return { ...v, tabela: centavos(cheio / Number(v.quantidade)), preco, variacao: contaPreco({ preco }) && antes ? ((preco - antes) / antes) * 100 : null };
    })
    .reverse();
}

/** Um item por preço praticado, do que mais vendeu ao que menos vendeu; no empate, o vendido por último vem antes. */
export function agruparPorPreco(vendas: VendaPreco[]): FaixaPreco[] {
  const mapa = new Map<number, FaixaPreco>();
  for (const v of vendas) {
    if (!contaPreco(v)) continue;
    const f = mapa.get(v.preco) ?? { preco: v.preco, precos: [v.preco], unidades: 0, vendas: 0, ultima: "" };
    f.unidades += Number(v.quantidade); f.vendas += 1;
    if (v.data_emissao > f.ultima) f.ultima = v.data_emissao;
    mapa.set(v.preco, f);
  }
  const ordenar = (l: FaixaPreco[]) => l.sort((a, b) => b.unidades - a.unidades || b.ultima.localeCompare(a.ultima));
  const juntas: FaixaPreco[] = [];
  for (const f of ordenar([...mapa.values()])) {
    const perto = juntas.find((j) => Math.abs(j.preco - f.preco) <= TOLERANCIA + 0.001);
    if (!perto) { juntas.push(f); continue; }
    perto.precos.push(f.preco); perto.unidades += f.unidades; perto.vendas += f.vendas;
    if (f.ultima > perto.ultima) perto.ultima = f.ultima;
  }
  return ordenar(juntas);
}

/** Preço médio por unidade, mínimo e máximo, por dia ou por mês, em ordem de data. */
export function serieDePrecos(vendas: VendaPreco[], porMes: boolean) {
  const mapa = new Map<string, { soma: number; un: number; min: number; max: number }>();
  for (const v of vendas) {
    if (!contaPreco(v)) continue;
    const k = v.data_emissao.slice(0, porMes ? 7 : 10), q = Number(v.quantidade);
    const p = mapa.get(k) ?? { soma: 0, un: 0, min: Infinity, max: 0 };
    p.soma += v.preco * q; p.un += q; p.min = Math.min(p.min, v.preco); p.max = Math.max(p.max, v.preco);
    mapa.set(k, p);
  }
  return [...mapa].sort(([a], [b]) => a.localeCompare(b))
    .map(([quando, p]) => ({ quando, media: p.soma / p.un, faixa: [p.min, p.max] as [number, number], unidades: p.un }));
}
