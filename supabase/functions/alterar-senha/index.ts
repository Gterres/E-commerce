// Troca a senha de outro usuário, a pedido de um administrador (tela Usuários do site).
// Quem pode trocar a senha de quem é decidido no banco, em pode_alterar_senha.
import { createClient } from "npm:@supabase/supabase-js@2";
import { tratar } from "./tratar.ts";

const url = Deno.env.get("SUPABASE_URL")!;
// Chaves novas (sb_secret_/sb_publishable_). As antigas ficam de reserva até o Supabase desligá-las (fim de 2026).
const chave = (novas: string, antiga: string): string =>
  JSON.parse(Deno.env.get(novas) || "{}").default ?? Deno.env.get(antiga)!;
const chaveSecreta = chave("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
const chavePublica = chave("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
const semSessao = { auth: { persistSession: false, autoRefreshToken: false } };

Deno.serve((req) =>
  tratar(req, {
    servico: createClient(url, chaveSecreta, semSessao),
    comoUsuario: (token) =>
      createClient(url, chavePublica, { ...semSessao, global: { headers: { Authorization: `Bearer ${token}` } } }),
  })
);
