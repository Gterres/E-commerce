/** Anel de progresso no estilo do modelo (círculo com valor no centro). */
export function Anel({ valor, cor, tamanho = 84, texto }: { valor: number; cor: string; tamanho?: number; texto?: string }) {
  const r = tamanho / 2 - 8;
  const c = 2 * Math.PI * r;
  const v = Math.max(0, Math.min(100, valor));
  return (
    <div style={{ width: tamanho, height: tamanho, borderRadius: "50%", boxShadow: "var(--neu-pequeno)", display: "grid", placeItems: "center", position: "relative", flexShrink: 0 }}>
      <svg width={tamanho} height={tamanho} style={{ position: "absolute", transform: "rotate(-90deg)" }}>
        <circle cx={tamanho / 2} cy={tamanho / 2} r={r} fill="none" stroke="var(--linha)" strokeWidth={6} />
        <circle cx={tamanho / 2} cy={tamanho / 2} r={r} fill="none" stroke={cor} strokeWidth={6} strokeLinecap="round"
          strokeDasharray={c} strokeDashoffset={c * (1 - v / 100)} style={{ transition: "stroke-dashoffset .6s" }} />
      </svg>
      <span style={{ fontWeight: 700, fontSize: tamanho > 70 ? 15 : 12 }}>{texto ?? `${v.toFixed(0)}%`}</span>
    </div>
  );
}
