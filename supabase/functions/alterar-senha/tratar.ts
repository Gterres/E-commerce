import type { SupabaseClient } from "npm:@supabase/supabase-js@2";

const SENHA_MINIMA = 8;
const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

const CABECALHOS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const responder = (status: number, corpo: Record<string, unknown>) =>
  new Response(JSON.stringify(corpo), { status, headers: { ...CABECALHOS, "Content-Type": "application/json" } });

export type Clientes = { servico: SupabaseClient; comoUsuario: (token: string) => SupabaseClient };

export async function tratar(req: Request, { servico, comoUsuario }: Clientes): Promise<Response> {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CABECALHOS });
  if (req.method !== "POST") return responder(405, { erro: "Método não permitido." });

  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return responder(401, { erro: "Entre na sua conta para continuar." });
  const { data: sessao, error: erroSessao } = await servico.auth.getUser(token);
  if (erroSessao || !sessao.user) return responder(401, { erro: "Sua sessão expirou. Entre novamente." });

  const corpo = await req.json().catch(() => null);
  const usuario = typeof corpo?.usuario === "string" ? corpo.usuario : "";
  const senha = typeof corpo?.senha === "string" ? corpo.senha : "";
  if (!UUID.test(usuario)) return responder(400, { erro: "Usuário inválido." });

  const { data: pode, error: erroPode } = await comoUsuario(token).rpc("pode_alterar_senha", { p_usuario: usuario });
  if (erroPode) {
    console.error("pode_alterar_senha", erroPode.message);
    return responder(500, { erro: "Não foi possível conferir sua permissão. Tente de novo." });
  }
  if (pode !== true) return responder(403, { erro: "Você não tem permissão para trocar a senha desse usuário." });
  if (senha.length < SENHA_MINIMA) return responder(400, { erro: `A senha precisa ter pelo menos ${SENHA_MINIMA} caracteres.` });

  const { error: erroSenha } = await servico.auth.admin.updateUserById(usuario, { password: senha });
  if (erroSenha) {
    if (erroSenha.code === "weak_password") return responder(400, { erro: "Senha fraca. Use uma senha mais longa, com letras e números." });
    console.error("updateUserById", erroSenha.message);
    return responder(500, { erro: "Não foi possível trocar a senha. Tente de novo." });
  }
  return responder(200, { ok: true });
}
