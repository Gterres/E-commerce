const brl = new Intl.NumberFormat("pt-BR", { style: "currency", currency: "BRL" });
const brlCompacto = new Intl.NumberFormat("pt-BR", { notation: "compact", maximumFractionDigits: 1 });
const inteiro = new Intl.NumberFormat("pt-BR", { maximumFractionDigits: 0 });

export const moeda = (v: number) => brl.format(Number(v) || 0);
export const moedaCurta = (v: number) => "R$ " + brlCompacto.format(Number(v) || 0);
export const numero = (v: number) => inteiro.format(Number(v) || 0);
export const pct = (v: number) => `${(Number(v) || 0).toFixed(0)}%`;

export function variacao(atual: number, anterior: number): number | null {
  if (!anterior) return null;
  return ((atual - anterior) / anterior) * 100;
}

export const isoDia = (d: Date) => {
  const z = new Date(d.getTime() - d.getTimezoneOffset() * 60000);
  return z.toISOString().slice(0, 10);
};
export const diaBR = (iso: string) => iso.slice(8, 10) + "/" + iso.slice(5, 7);
export const dataBR = (iso: string) => iso.slice(8, 10) + "/" + iso.slice(5, 7) + "/" + iso.slice(0, 4);

// Paleta da identidade visual (rosa, laranja, verde, azul, roxo)
export const CORES = ["#EC5B7E", "#F6A93B", "#2EC4A0", "#3AA7E3", "#8C6CF2", "#F0786A", "#5CC8D6", "#B58CF0", "#9AA5B8"];
