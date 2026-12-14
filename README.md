# Sistema de Controle de E-commerce — Customic

Sistema web para acompanhar a operação de e-commerce da Customic: vendas, faturamento, estoque e reposição.

## Banco de dados (Supabase)

As migrações estão em `supabase/migrations/`, e `supabase/instalar_tudo.sql` junta todas num arquivo só.

**Para instalar:** abra o Supabase, vá em **SQL Editor → New query**, cole o conteúdo de `supabase/instalar_tudo.sql` e clique em **Run**.

### Contas e níveis de acesso
| Papel | O que pode fazer |
|---|---|
| admin | tudo: usuários, canais, parâmetros e dados |
| editor | sobe planilhas e altera dados |
| visualizador | só consulta |

O **primeiro usuário** criado vira admin. Os demais entram como visualizador, e o admin muda o papel deles na tabela `perfis`.

### Importação diária (regras confirmadas em 14/12/2026)
- `importar_vendas_bling(linhas)`: relatório de notas do Bling. Remove canceladas, loja "-" e clientes com AMAZON ou PULZ; converte a loja em canal (`mapa_lojas_bling`). `total` = Valor total + IPI + Frete − Desconto. Reenviar a mesma nota substitui a anterior.
- `importar_estoque_bling(linhas, data)`: saldo de venda do Bling.
- `importar_estoque_microvix(linhas, data)`: saldo do Microvix (de onde sai a reposição).

### Visões para os painéis
- `v_faturamento_diario`: faturamento, pedidos, unidades e custo por dia e canal.
- `v_pedidos`: um pedido por linha, com o valor total do pedido.
- `v_vendas_produto`: vendas por SKU, canal e dia.
- `v_reposicao`: SKUs com venda nos últimos 6 meses e saldo abaixo de 3 no Bling. Só repõe quando o Microvix cobre a quantidade completa. Os limites ficam na tabela `parametros`.
