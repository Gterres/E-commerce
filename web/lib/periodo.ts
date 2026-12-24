import { isoDia } from "@/lib/format";

export type Preset = "7d" | "30d" | "90d" | "6m" | "mes" | "mes_ant" | "ano" | "12m" | "tudo" | "custom";

export function intervalo(p: Preset, ref: Date): [string, string] {
  const d = new Date(ref);
  if (p === "7d") { const i = new Date(d); i.setDate(d.getDate() - 6); return [isoDia(i), isoDia(d)]; }
  if (p === "30d") { const i = new Date(d); i.setDate(d.getDate() - 29); return [isoDia(i), isoDia(d)]; }
  if (p === "90d") { const i = new Date(d); i.setDate(d.getDate() - 89); return [isoDia(i), isoDia(d)]; }
  if (p === "6m") return [isoDia(new Date(d.getFullYear(), d.getMonth() - 5, 1)), isoDia(d)];
  if (p === "mes_ant") { const i = new Date(d.getFullYear(), d.getMonth() - 1, 1); const f = new Date(d.getFullYear(), d.getMonth(), 0); return [isoDia(i), isoDia(f)]; }
  if (p === "ano") return [isoDia(new Date(d.getFullYear(), 0, 1)), isoDia(d)];
  if (p === "12m") return [isoDia(new Date(d.getFullYear() - 1, d.getMonth() + 1, 1)), isoDia(d)];
  if (p === "tudo") return ["2020-01-01", isoDia(d)];
  return [isoDia(new Date(d.getFullYear(), d.getMonth(), 1)), isoDia(d)];
}
