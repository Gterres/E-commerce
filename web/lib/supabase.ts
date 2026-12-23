import { createClient } from "@supabase/supabase-js";

export const supabase = createClient(
  process.env.NEXT_PUBLIC_SUPABASE_URL!,
  process.env.NEXT_PUBLIC_SUPABASE_KEY!,
  { auth: { persistSession: true, autoRefreshToken: true } }
);

export type Papel = "admin" | "editor" | "visualizador";
export type Perfil = { id: string; nome: string | null; email: string | null; papel: Papel; ativo: boolean; principal: boolean };
