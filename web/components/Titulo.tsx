export function Titulo({ leve, forte, sub }: { leve: string; forte: string; sub?: string }) {
  return (
    <div>
      <h1 className="titulo">{leve} <b>{forte}</b></h1>
      <div className="pontos"><i /><i /><i /></div>
      {sub && <div className="subtitulo">{sub}</div>}
    </div>
  );
}
