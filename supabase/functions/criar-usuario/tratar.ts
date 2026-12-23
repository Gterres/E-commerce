import type { SupabaseClient } from "npm:@supabase/supabase-js@2";

const PAPEIS = ["admin", "editor", "visualizador"];
export const SENHA_MINIMA = 8;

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

  // 1. Quem está chamando? Precisa ser um administrador ativo.
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return responder(401, { erro: "Entre na sua conta para continuar." });
  const { data: sessao, error: erroSessao } = await servico.auth.getUser(token);
  if (erroSessao || !sessao.user) return responder(401, { erro: "Sua sessão expirou. Entre novamente." });
  const chamador = comoUsuario(token);
  const { data: ehAdmin, error: erroAdmin } = await chamador.rpc("eh_admin");
  if (erroAdmin) {
    console.error("eh_admin", erroAdmin.message);
    return responder(500, { erro: "Não foi possível conferir sua permissão. Tente de novo." });
  }
  if (ehAdmin !== true) return responder(403, { erro: "Apenas administradores podem criar logins." });

  // 2. Dados do novo login
  const corpo = await req.json().catch(() => null);
  const nome = typeof corpo?.nome === "string" ? corpo.nome.trim() : "";
  const email = typeof corpo?.email === "string" ? corpo.email.trim().toLowerCase() : "";
  const senha = typeof corpo?.senha === "string" ? corpo.senha : "";
  const papel = corpo?.papel;
  if (!nome) return responder(400, { erro: "Informe o nome." });
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return responder(400, { erro: "Informe um e-mail válido." });
  if (senha.length < SENHA_MINIMA) return responder(400, { erro: `A senha precisa ter pelo menos ${SENHA_MINIMA} caracteres.` });
  if (!PAPEIS.includes(papel)) return responder(400, { erro: "Escolha um nível de acesso válido." });

  // 3. Cria a conta (o gatilho do banco cria o perfil, ainda bloqueado)
  const { data: novo, error: erroCriar } = await servico.auth.admin.createUser({
    email, password: senha, email_confirm: true, user_metadata: { nome },
  });
  if (erroCriar || !novo.user) {
    if (erroCriar?.code === "email_exists") return responder(409, { erro: "Já existe uma conta com esse e-mail." });
    if (erroCriar?.code === "weak_password") return responder(400, { erro: "Senha fraca. Use uma senha mais longa, com letras e números." });
    console.error("createUser", erroCriar?.message);
    return responder(500, { erro: "Não foi possível criar o login. Tente de novo." });
  }

  // 4. Define o nível e libera o acesso. Se falhar, desfaz para não sobrar conta pela metade.
  const { error: erroPapel } = await chamador.rpc("definir_papel", { p_usuario: novo.user.id, p_papel: papel, p_ativo: true });
  if (erroPapel) {
    console.error("definir_papel", erroPapel.message);
    const { error: erroDesfazer } = await servico.auth.admin.deleteUser(novo.user.id);
    if (erroDesfazer) {
      console.error("deleteUser", erroDesfazer.message);
      return responder(500, { erro: "A conta foi criada, mas ficou bloqueada. Libere o acesso na lista abaixo." });
    }
    return responder(500, { erro: "Não foi possível liberar o acesso, então o login não foi criado. Tente de novo." });
  }
  return responder(201, { id: novo.user.id, email });
}
