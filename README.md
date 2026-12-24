# Sistema de Controle de E-commerce — Customic

Sistema web para acompanhar a operação de e-commerce da Customic: vendas, faturamento, estoque e reposição.

## Banco de dados (Supabase)

As migrações estão em `supabase/migrations/`, e `supabase/instalar_tudo.sql` junta todas num arquivo só.

**Para instalar:** abra o Supabase, vá em **SQL Editor → New query**, cole o conteúdo de `supabase/instalar_tudo.sql` e clique em **Run**.

### Contas e níveis de acesso
| Papel | O que pode fazer |
|---|---|
| Adm principal | tudo, e é o único que troca a senha, bloqueia ou rebaixa administradores. Só existe um, e ninguém altera o acesso dele |
| admin | usuários (menos alterar outros administradores), canais, parâmetros e dados |
| editor | sobe planilhas e altera dados |
| visualizador | só consulta |

O **primeiro usuário** criado vira Adm principal. Os demais entram como visualizador, e o admin muda o papel deles na tabela `perfis`.

### Importação diária (regras confirmadas em 14/12/2026)
- `importar_vendas_bling(linhas)`: relatório de notas do Bling. Remove canceladas, loja "-" e clientes com AMAZON ou PULZ; converte a loja em canal (`mapa_lojas_bling`). `total` = Valor total + IPI + Frete − Desconto. Reenviar a mesma nota substitui a anterior.
- `importar_estoque_bling(linhas, data)`: saldo de venda do Bling.
- `importar_estoque_microvix(linhas, data)`: saldo do Microvix (de onde sai a reposição).

### Visões para os painéis
- `v_faturamento_diario`: faturamento, pedidos, unidades e custo por dia e canal.
- `v_pedidos`: um pedido por linha, com o valor total do pedido.
- `v_vendas_produto`: vendas por SKU, canal e dia.
- `v_reposicao`: SKUs com venda nos últimos 6 meses e saldo abaixo de 3 no Bling. Só repõe quando o Microvix cobre a quantidade completa. Os limites ficam na tabela `parametros`. `vendas_90d` e `vendas_30d` são as unidades vendidas até a data do estoque Bling, somando todos os canais.
- `v_lista_compra`: SKUs vendidos nos 90 dias até a data do estoque Bling, com saldo no Bling e no Microvix e a situação (Comprar, Transferir, Fora da planilha do Bling, Com saldo). `campeao` marca os que somam 80% do faturamento do período, sem FULL e Amazon FBA. A quantidade a comprar é calculada na tela (`web/lib/compras.ts`): média de 90 dias × dias escolhidos − saldos.
- `buscar_produtos(termo)`: SKUs vendidos que batem com o código ou a descrição, para a busca da tela Preços.

### Produtos em excesso
`produtos_excesso` guarda a lista e a onda de cada SKU (`ondas_excesso`). `painel_excesso(inicio, fim)` devolve a lista com o vendido no período, somando todos os canais, pela data da nota e com o mesmo `total` do painel de Vendas. Retirar um produto preenche `retirado_em`: ele sai da lista e dos totais, mas pode voltar.

### Curva ABC
`classificar_abc(inicio, fim, criterio, canais)` ordena os produtos vendidos no período por faturamento ou por unidades: A são os que somam 80% (incluindo o que cruza os 80%), B vai até 95% e C é o resto. Sem `canais`, soma todos.

`painel_abc` junta o saldo atual e a venda por dia. Dias de estoque = saldo ÷ média diária dos 90 dias até a data do estoque Bling, sem FULL e Amazon FBA, que saem de outro estoque. Essa média não muda com o período nem com o canal escolhidos na tela.

### Metas por canal
`metas_canais` guarda a meta de cada canal por mês. `painel_metas(mes)` devolve meta, vendido e projeção, com o mesmo `total` do painel de Vendas; FULL conta na meta do Mercado Livre Customic e Amazon FBA na da Amazon. A projeção soma o vendido até o último dia completo com a média das últimas 4 semanas para cada dia da semana que falta. O dia do upload não entra na média, porque a planilha sobe de manhã. `salvar_metas_canais(mes, metas)` grava o mês inteiro.

### Campanhas
Cada campanha é de um canal e tem período, produtos e descrição. Conta como venda da campanha o item que é produto dela, no canal e no período (data da nota), em pedido com o mínimo de peças da campanha (`min_pecas`; no compre 1 leve 3, use 3). O valor é o mesmo `total` do painel de Vendas, e o ticket médio é o vendido dividido pelos pedidos.

`canais.canal_principal` liga FULL ao Mercado Livre Customic e Amazon FBA à Amazon, para somar os dois na mesma campanha.

### Lucro real (em espera)
`painel_lucro(inicio, fim)` calcula, por canal e por produto: venda (`total`) − custo completo − comissão e taxa por peça − frete − imposto − anúncios.

- `custos_produtos`: custo completo por SKU. O `preco_custo` das notas do Bling só aparece para consulta.
- `taxas_canais`: médias por canal. Comissão e frete em % incidem na venda sem o frete cobrado do cliente; imposto e anúncios, na venda total. O frete pode ser em % (`frete_pct`) ou por pedido (`frete_pedido`, dividido pelas peças): basta um, e os dois juntos se somam.
- Vazio é "não informado", diferente de zero. Canal ou produto com qualquer dado faltando fica sem lucro.
- `parametros.lucro_liberado` começa em 0 e a função não devolve lucro nenhum. Um admin libera na tela quando os dados do período estão completos.
- Custos e taxas não têm vigência: mudar um valor recalcula também os períodos passados. Devoluções e reembolsos não entram.

## Site (pasta `web/`)

Next.js 15 + Supabase. Telas: **Vendas** (painel com cartões interativos), **Lucro** (em espera, até os custos ficarem completos), **Metas** (meta do mês, quanto falta e projeção por canal), **Campanhas** (por canal), **Preços** (histórico por SKU: últimas vendas, variação e unidades por preço), **Curva ABC** (classe de cada produto e dias de estoque), **Reposição**, **Compras** (alertas de estoque e lista de compra), **Excesso** (lista por onda e quanto vendeu), **Upload diário** (editor/admin) e **Usuários** (admin).

### Publicar na Vercel
1. Em [vercel.com](https://vercel.com), clique em **Add New → Project** e importe o repositório `Gterres/E-commerce`.
2. Em **Root Directory**, escolha `web`.
3. Em **Environment Variables**, cadastre:
   - `NEXT_PUBLIC_SUPABASE_URL`: a URL do projeto (Supabase → Project Settings → API)
   - `NEXT_PUBLIC_SUPABASE_KEY`: a chave **publishable** (`sb_publishable_...`). Nunca use a secret/service_role.
4. Clique em **Deploy**.
5. No Supabase, vá em **Authentication → URL Configuration** e coloque o endereço da Vercel em **Site URL**.

### Rodar localmente
```bash
cd web
cp .env.example .env.local   # preencha as duas variáveis
npm install
npm run dev
```

### Troca de senha
Em **Usuários**, o botão **Trocar senha** define uma senha nova para outra pessoa. Usa a Edge Function `alterar-senha`; quem pode trocar a senha de quem é decidido no banco, em `pode_alterar_senha`.

### Novos usuários
Um admin cria o login em **Usuários → Novo usuário**, com nome, e-mail, senha e nível de acesso. A conta já sai liberada.

Quem se cadastra sozinho em "Criar conta", na tela de login, fica bloqueado até um admin liberar em **Usuários**.

O cadastro pelo admin usa a Edge Function `criar-usuario` (`supabase/functions/criar-usuario`), publicada no Supabase. Ela confere se quem chamou é admin ativo e é o único lugar que usa a chave secreta.
