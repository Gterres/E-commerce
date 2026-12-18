import Papa from "papaparse";

import { lerAbaXlsx, serialParaIso, type Celula } from "./xlsx";

export type TipoPlanilha = "vendas_bling" | "estoque_bling" | "estoque_microvix" | "vendas_historico";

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
  vendas_historico: "Histórico de vendas (planilha VENDAS E-COMMERCE)",
};

export type LinhaHistorico = {
  numero: number; emissao: string; loja: string; codigo: string; descricao: string | null; unidade: string | null;
  quantidade: number; valor_unitario: number; valor_total: number; base_ipi: number; ipi: number; frete: number;
  desconto: number; valor_final: number; razao_social: string | null; cnpj: string | null; uf_unidade: string | null;
};

/**
 * Planilha de histórico (aba DADOS). Linhas repetidas da mesma nota (Número + data/hora)
 * e mesmo SKU são somadas, para o reenvio não duplicar nada.
 */
export async function lerHistoricoVendas(arquivo: File): Promise<LinhaHistorico[]> {
  const { linhas, data1904 } = await lerAbaXlsx(arquivo, "DADOS");
  const cab = (linhas[0] || []).map((c) => String(c ?? "").trim().toLowerCase());
  const col = (nome: string) => {
    const i = cab.indexOf(nome.toLowerCase());
    if (i < 0) throw new Error(`Coluna "${nome}" não encontrada na aba DADOS`);
    return i;
  };
  const C = {
    numero: col("Número"), hora: col("hora emissão"), data: col("Data de emissão"), loja: col("Nome da Loja"),
    codigo: col("Código"), descricao: col("Descrição"), unidade: col("Unidade"), quantidade: col("Quantidade"),
    valor_unitario: col("Valor unitário"), valor_total: col("Valor total"), base_ipi: col("Base IPI"), ipi: col("IPI"),
    frete: col("Frete"), desconto: col("Desconto"), valor_final: col("Valor Final"), razao_social: col("Razão Social"),
    cnpj: col("CNPJ"), uf_unidade: cab.indexOf("coluna1"),
  };
  const num = (v: Celula) => (typeof v === "number" ? v : typeof v === "string" && v.trim() ? Number(v.replace(/\./g, "").replace(",", ".")) || 0 : 0);
  const txt = (v: Celula) => (v == null || v === "" ? null : String(v).trim());
  const quando = (hora: Celula, data: Celula): string | null => {
    if (typeof hora === "number") return serialParaIso(hora, data1904);
    const m = typeof hora === "string" ? hora.trim().match(/^(\d{2})\/(\d{2})\/(\d{4})(?:\s+(\d{2}):(\d{2})(?::(\d{2}))?)?/) : null;
    if (m) return `${m[3]}-${m[2]}-${m[1]} ${m[4] || "00"}:${m[5] || "00"}:${m[6] || "00"}`;
    if (typeof data === "number") return serialParaIso(data, data1904);
    return null;
  };
  const somar = ["quantidade", "valor_total", "base_ipi", "ipi", "frete", "desconto", "valor_final"] as const;
  const mapa = new Map<string, LinhaHistorico>();
  for (const l of linhas.slice(1)) {
    const numero = num(l[C.numero]);
    const emissao = quando(l[C.hora], l[C.data]);
    const codigo = txt(l[C.codigo]);
    if (!numero || !emissao || !codigo) continue;
    const nova: LinhaHistorico = {
      numero, emissao, loja: txt(l[C.loja]) || "", codigo, descricao: txt(l[C.descricao]), unidade: txt(l[C.unidade]),
      quantidade: num(l[C.quantidade]), valor_unitario: num(l[C.valor_unitario]), valor_total: num(l[C.valor_total]),
      base_ipi: num(l[C.base_ipi]), ipi: num(l[C.ipi]), frete: num(l[C.frete]), desconto: num(l[C.desconto]),
      valor_final: num(l[C.valor_final]), razao_social: txt(l[C.razao_social]), cnpj: txt(l[C.cnpj]),
      uf_unidade: C.uf_unidade >= 0 ? txt(l[C.uf_unidade]) : null,
    };
    const chave = `${numero}|${emissao}|${codigo}`;
    const atual = mapa.get(chave);
    if (atual) for (const k of somar) atual[k] += nova[k];
    else mapa.set(chave, nova);
  }
  return [...mapa.values()];
}
