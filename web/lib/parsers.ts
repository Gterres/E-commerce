import Papa from "papaparse";

export type TipoPlanilha = "vendas_bling" | "estoque_bling" | "estoque_microvix";

/** Lê um arquivo como texto, tentando UTF-8 e caindo para Windows-1252 se houver caracteres inválidos. */
export async function lerTexto(arquivo: File): Promise<string> {
  const buf = await arquivo.arrayBuffer();
  const utf8 = new TextDecoder("utf-8").decode(buf);
  if (!utf8.includes("�")) return utf8;
  return new TextDecoder("windows-1252").decode(buf);
}

/** CSV do Bling (separador ;). Devolve linhas com as chaves = nomes das colunas. */
export function lerCsvBling(texto: string): Record<string, string>[] {
  const r = Papa.parse<Record<string, string>>(texto.replace(/^﻿/, ""), {
    header: true,
    delimiter: ";",
    skipEmptyLines: true,
    transformHeader: (h) => h.trim(),
  });
  return r.data;
}

/** Descobre o tipo de planilha pelo conteúdo. */
export function detectarTipo(texto: string): TipoPlanilha | null {
  const inicio = texto.slice(0, 3000);
  if (/Saldo por Empresas|ExportacaoSaldoEmpresa/i.test(inicio)) return "estoque_microvix";
  if (/Data de emiss/i.test(inicio) && /Nome da Loja/i.test(inicio)) return "vendas_bling";
  if (/Data última venda|Data ultima venda/i.test(inicio) && /GTIN/i.test(inicio)) return "estoque_bling";
  return null;
}

export type LinhaMicrovix = {
  codigo: string; nome: string; referencia: string; tipo_produto: string | null; empresa: string; saldo: string;
};

/** O "xls" do Microvix é uma página HTML com tabelas. */
export function lerMicrovix(html: string): LinhaMicrovix[] {
  const doc = new DOMParser().parseFromString(html, "text/html");
  const empresa = (doc.body.textContent || "").match(/Empresa\(s\):\s*(\d+)/)?.[1] ?? "";
  const linhas: LinhaMicrovix[] = [];
  let tipo: string | null = null;
  doc.querySelectorAll("tr").forEach((tr) => {
    const c = Array.from(tr.querySelectorAll("td,th")).map((td) => (td.textContent || "").replace(/\s+/g, " ").trim());
    if (!c.length) return;
    if (c[0].startsWith("Tipo de Produto:") && (c.length === 1 || c[1] !== "Todos")) {
      tipo = c[0].split(":").slice(1).join(":").trim();
      return;
    }
    if (!/^\d+$/.test(c[0]) || c.length < 6) return;
    const nums = c.slice(4).filter((x) => /^-?[\d.]+,\d+$/.test(x));
    if (!nums.length) return;
    linhas.push({ codigo: c[0], nome: c[1], referencia: c[2], tipo_produto: tipo, empresa, saldo: nums[nums.length - 1] });
  });
  return linhas;
}

export const NOMES_TIPO: Record<TipoPlanilha, string> = {
  vendas_bling: "Vendas (notas do Bling)",
  estoque_bling: "Estoque de venda (Bling)",
  estoque_microvix: "Estoque Microvix",
};
