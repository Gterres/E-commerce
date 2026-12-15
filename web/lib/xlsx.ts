// Leitor mínimo de .xlsx no navegador (sem dependências): abre o zip com
// DecompressionStream e lê só a aba pedida. Valores numéricos voltam como number
// (datas do Excel são números de série; use serialParaIso).

type Entrada = { nome: string; metodo: number; tamanho: number; offset: number };

function entradasZip(buf: ArrayBuffer): Map<string, Entrada> {
  const dv = new DataView(buf);
  let eocd = -1;
  for (let i = buf.byteLength - 22; i >= Math.max(0, buf.byteLength - 66000); i--) {
    if (dv.getUint32(i, true) === 0x06054b50) { eocd = i; break; }
  }
  if (eocd < 0) throw new Error("Arquivo .xlsx inválido");
  const total = dv.getUint16(eocd + 10, true);
  let p = dv.getUint32(eocd + 16, true);
  const dec = new TextDecoder();
  const mapa = new Map<string, Entrada>();
  for (let n = 0; n < total; n++) {
    if (dv.getUint32(p, true) !== 0x02014b50) throw new Error("Zip corrompido");
    const metodo = dv.getUint16(p + 10, true);
    const tamanho = dv.getUint32(p + 20, true);
    const ln = dv.getUint16(p + 28, true), le = dv.getUint16(p + 30, true), lc = dv.getUint16(p + 32, true);
    const offset = dv.getUint32(p + 42, true);
    const nome = dec.decode(new Uint8Array(buf, p + 46, ln));
    mapa.set(nome, { nome, metodo, tamanho, offset });
    p += 46 + ln + le + lc;
  }
  return mapa;
}

async function lerEntrada(buf: ArrayBuffer, e: Entrada): Promise<string> {
  const dv = new DataView(buf);
  const ini = e.offset + 30 + dv.getUint16(e.offset + 26, true) + dv.getUint16(e.offset + 28, true);
  const dados = new Uint8Array(buf, ini, e.tamanho);
  if (e.metodo === 0) return new TextDecoder().decode(dados);
  if (e.metodo !== 8) throw new Error("Compressão não suportada no .xlsx");
  const fluxo = new Blob([dados]).stream().pipeThrough(new DecompressionStream("deflate-raw"));
  return await new Response(fluxo).text();
}

const ENT: Record<string, string> = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'" };
function xmlTexto(s: string): string {
  return s.replace(/&(#x[0-9a-f]+|#\d+|amp|lt|gt|quot|apos);/gi, (_, c: string) =>
    c[0] === "#" ? String.fromCodePoint(c[1] === "x" || c[1] === "X" ? parseInt(c.slice(2), 16) : parseInt(c.slice(1), 10)) : ENT[c] ?? _);
}
function textos(si: string): string {
  // junta os <t> do item, ignorando a transcrição fonética (<rPh>)
  return xmlTexto(si.replace(/<rPh\b[\s\S]*?<\/rPh>/g, "").replace(/<t\b[^>]*\/>/g, "")
    .match(/<t\b[^>]*>[\s\S]*?<\/t>/g)?.map((t) => t.replace(/^<t\b[^>]*>|<\/t>$/g, "")).join("") ?? "");
}
function attr(s: string, nome: string): string | undefined {
  return s.match(new RegExp(`\\b${nome}="([^"]*)"`))?.[1];
}
function colunaIdx(letras: string): number {
  let n = 0;
  for (const ch of letras) n = n * 26 + (ch.charCodeAt(0) - 64);
  return n - 1;
}

export type Celula = string | number | boolean | null;

/** Nomes das abas e leitura de uma aba como matriz (linha 0 = cabeçalho). */
export async function lerAbaXlsx(arquivo: File, aba: string): Promise<{ linhas: Celula[][]; data1904: boolean }> {
  const buf = await arquivo.arrayBuffer();
  const zip = entradasZip(buf);
  const ler = async (nome: string) => { const e = zip.get(nome); return e ? lerEntrada(buf, e) : ""; };

  const wb = await ler("xl/workbook.xml");
  const data1904 = /date1904="(1|true)"/.test(wb);
  const folhas = [...wb.matchAll(/<sheet\b[^>]*>/g)].map((m) => ({ nome: xmlTexto(attr(m[0], "name") || ""), rid: attr(m[0], "r:id") }));
  const folha = folhas.find((f) => f.nome.trim().toUpperCase() === aba.toUpperCase());
  if (!folha) throw new Error(`A planilha não tem a aba "${aba}"`);
  const rels = await ler("xl/_rels/workbook.xml.rels");
  const rel = [...rels.matchAll(/<Relationship\b[^>]*>/g)].map((m) => m[0]).find((r) => attr(r, "Id") === folha.rid);
  let alvo = rel ? attr(rel, "Target") || "" : "";
  alvo = alvo.startsWith("/") ? alvo.slice(1) : `xl/${alvo}`;

  const ss = await ler("xl/sharedStrings.xml");
  const compart = [...ss.matchAll(/<si>([\s\S]*?)<\/si>|<si\/>/g)].map((m) => (m[1] ? textos(m[1]) : ""));

  const xml = await ler(alvo);
  const linhas: Celula[][] = [];
  const reLinha = /<row\b([^>]*?)(?:\/>|>([\s\S]*?)<\/row>)/g;
  const reCel = /<c\b([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g;
  let mLinha: RegExpExecArray | null;
  let proxima = 0;
  while ((mLinha = reLinha.exec(xml))) {
    const r = Number(attr(mLinha[1], "r") || proxima + 1) - 1;
    proxima = r + 1;
    const linha: Celula[] = [];
    const corpo = mLinha[2] || "";
    let mCel: RegExpExecArray | null;
    reCel.lastIndex = 0;
    let col = 0;
    while ((mCel = reCel.exec(corpo))) {
      const ref = attr(mCel[1], "r");
      if (ref) col = colunaIdx(ref.replace(/\d+/g, ""));
      const t = attr(mCel[1], "t");
      const dentro = mCel[2] || "";
      const v = dentro.match(/<v>([\s\S]*?)<\/v>/)?.[1];
      let valor: Celula = null;
      if (t === "s") valor = v != null ? compart[Number(v)] ?? "" : null;
      else if (t === "inlineStr") valor = textos(dentro.match(/<is>([\s\S]*?)<\/is>/)?.[1] || "");
      else if (t === "str") valor = v != null ? xmlTexto(v) : null;
      else if (t === "b") valor = v === "1";
      else if (t === "e") valor = null;
      else if (v != null && v !== "") valor = Number(v);
      linha[col] = valor;
      col++;
    }
    linhas[r] = linha;
  }
  return { linhas: Array.from(linhas, (l) => l || []), data1904 };
}

/** Número de série do Excel -> "AAAA-MM-DD HH:MM:SS" (sem fuso). */
export function serialParaIso(serial: number, data1904 = false): string {
  const seg = Math.round((serial + (data1904 ? 1462 : 0)) * 86400);
  const d = new Date(Date.UTC(1899, 11, 30) + seg * 1000);
  return d.toISOString().slice(0, 19).replace("T", " ");
}
