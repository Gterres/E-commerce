export const SENHA_MINIMA = 8;

/** Senha aleatória sem caracteres que se confundem (0/O, 1/l/I). */
export function gerarSenha() {
  const letras = "abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  const limite = 256 - (256 % letras.length);
  let senha = "";
  while (senha.length < 12) {
    const [n] = crypto.getRandomValues(new Uint8Array(1));
    if (n < limite) senha += letras[n % letras.length];
  }
  return senha;
}

export const textoAcesso = (email: string | null, senha: string) =>
  `Acesso ao sistema: ${window.location.origin}/login\nE-mail: ${email}\nSenha: ${senha}`;
