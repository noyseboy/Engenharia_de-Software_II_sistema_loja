-- =====================================================================
-- Banco: loja_administrador
-- Extra: consultas de apoio para o serviço Administrador e os relatórios
-- =====================================================================
-- COMO USAR
--   Execute UMA consulta por vez (selecione o trecho e use Ctrl+Enter).
--   Os valores com dois pontos (:data_inicio, :id_variacao...) são
--   PARÂMETROS: o DBeaver abre uma janela pedindo o valor. No código do
--   serviço (JDBC, SQLAlchemy etc.) troque por parâmetros do driver
--   (?, $1, :nome). NUNCA monte o SQL concatenando texto (SQL injection).
--
-- ÍNDICE
--   1. Estoque por variação
--   2. Pedidos por status
--   3. Vendas por período
--   4. Produtos mais vendidos
--   5. [ALTERA DADOS] Criar pedido com reserva de estoque (UC01)
--   6. [ALTERA DADOS] Cancelar pedido com reposição de estoque (UC02)
--
-- As consultas 5 e 6 terminam em ROLLBACK de propósito: elas servem para
-- ver o passo a passo sem mexer nos dados. No código do serviço, o
-- final correto é COMMIT.
-- =====================================================================


-- =====================================================================
-- 1. ESTOQUE POR VARIAÇÃO
-- Quanto resta de cada produto, tamanho e cor, com alerta.
-- Limite de "estoque baixo" = 3 unidades (sugestão; a equipe pode mudar).
-- =====================================================================
SELECT c.nome  AS categoria,
       p.nome  AS produto,
       v.tamanho,
       v.cor,
       v.quantidade_estoque,
       CASE WHEN v.quantidade_estoque = 0 THEN 'SEM ESTOQUE'
            WHEN v.quantidade_estoque <= 3 THEN 'ESTOQUE BAIXO'
            ELSE 'OK' END AS situacao,
       p.ativo AS produto_ativo
FROM variacao v
JOIN produto   p ON p.id_produto   = v.id_produto
JOIN categoria c ON c.id_categoria = p.id_categoria
ORDER BY c.nome, p.nome, v.tamanho, v.cor;

-- 1.1 Só o que precisa repor (sem estoque ou estoque baixo, produtos ativos)
-- SELECT p.nome AS produto, v.tamanho, v.cor, v.quantidade_estoque
-- FROM variacao v JOIN produto p ON p.id_produto = v.id_produto
-- WHERE p.ativo AND v.quantidade_estoque <= 3
-- ORDER BY v.quantidade_estoque, p.nome;


-- =====================================================================
-- 2. PEDIDOS POR STATUS
-- =====================================================================
-- 2.1 Resumo: quantos pedidos em cada etapa (mostra também os com zero)
SELECT s.status,
       COUNT(p.id_pedido)                AS quantidade,
       COALESCE(SUM(p.valor_total), 0)   AS valor_total
FROM (VALUES ('ABERTO',1), ('SEPARADO',2), ('ENVIADO',3), ('ENTREGUE',4), ('CANCELADO',5))
     AS s(status, ordem)
LEFT JOIN pedido p ON p.status = s.status
GROUP BY s.status, s.ordem
ORDER BY s.ordem;

-- 2.2 Lista dos pedidos de um status (parâmetro :status, ex.: ABERTO)
SELECT p.numero_pedido,
       p.data_pedido,
       p.id_usuario,
       p.valor_total,
       COUNT(i.id_item)                 AS itens,
       pg.forma                         AS pagamento,
       pg.situacao                      AS situacao_pagamento
FROM pedido p
LEFT JOIN item_pedido i ON i.id_pedido = p.id_pedido
LEFT JOIN pagamento  pg ON pg.id_pedido = p.id_pedido
WHERE p.status = :status
GROUP BY p.id_pedido, p.numero_pedido, p.data_pedido, p.id_usuario, p.valor_total, pg.forma, pg.situacao
ORDER BY p.data_pedido;


-- =====================================================================
-- 3. VENDAS POR PERÍODO (base do relatório em PDF, RF13)
-- Parâmetros: :data_inicio e :data_fim (formato AAAA-MM-DD, ambos inclusos).
-- REGRA ADOTADA: "venda" = pedido que NÃO está cancelado. Se a equipe
-- decidir contar só entregues, troque a condição por: p.status = 'ENTREGUE'
-- =====================================================================
-- 3.1 Totais do período
SELECT COUNT(*)                          AS pedidos,
       COALESCE(SUM(p.valor_total), 0)   AS faturamento,
       ROUND(AVG(p.valor_total), 2)      AS ticket_medio
FROM pedido p
WHERE p.status <> 'CANCELADO'
  AND p.data_pedido >= CAST(:data_inicio AS date)
  AND p.data_pedido <  CAST(:data_fim AS date) + 1;

-- 3.2 Vendas dia a dia
SELECT CAST(p.data_pedido AS date)       AS dia,
       COUNT(*)                          AS pedidos,
       SUM(p.valor_total)                AS faturamento
FROM pedido p
WHERE p.status <> 'CANCELADO'
  AND p.data_pedido >= CAST(:data_inicio AS date)
  AND p.data_pedido <  CAST(:data_fim AS date) + 1
GROUP BY CAST(p.data_pedido AS date)
ORDER BY dia;


-- =====================================================================
-- 4. PRODUTOS MAIS VENDIDOS (apoio ao relatório; mesmos parâmetros da 3)
-- =====================================================================
SELECT pr.nome                           AS produto,
       SUM(i.quantidade)                 AS unidades_vendidas,
       SUM(i.quantidade * i.preco_unitario) AS faturamento
FROM item_pedido i
JOIN pedido   p  ON p.id_pedido   = i.id_pedido
JOIN variacao v  ON v.id_variacao = i.id_variacao
JOIN produto  pr ON pr.id_produto = v.id_produto
WHERE p.status <> 'CANCELADO'
  AND p.data_pedido >= CAST(:data_inicio AS date)
  AND p.data_pedido <  CAST(:data_fim AS date) + 1
GROUP BY pr.id_produto, pr.nome
ORDER BY unidades_vendidas DESC, pr.nome;


-- =====================================================================
-- 5. [ALTERA DADOS] CRIAR PEDIDO COM RESERVA DE ESTOQUE (UC01)
-- Parâmetros: :id_usuario, :endereco, :id_variacao, :qtd, :forma
-- Tudo na MESMA transação: se qualquer passo falhar, nada fica gravado.
-- Um item por pedido neste exemplo; com vários itens, repita os passos
-- 1 e 3 para cada um.
-- =====================================================================
BEGIN;

-- Passo 1: reserva o estoque. A condição "quantidade_estoque >= :qtd" evita
-- que dois clientes comprem a última peça ao mesmo tempo.
-- SE NÃO RETORNAR NENHUMA LINHA: não havia estoque => dê ROLLBACK e avise
-- o cliente (fluxo alternativo do UC01).
UPDATE variacao
   SET quantidade_estoque = quantidade_estoque - :qtd
 WHERE id_variacao = :id_variacao
   AND quantidade_estoque >= :qtd
RETURNING id_variacao, quantidade_estoque AS estoque_restante;

-- Passo 2: cria o pedido (número, status ABERTO e datas são gerados pelo banco).
-- No serviço, guarde o id_pedido devolvido pelo RETURNING.
INSERT INTO pedido (id_usuario, endereco_entrega)
VALUES (:id_usuario, :endereco)
RETURNING id_pedido, numero_pedido;

-- Passo 3: item com o PREÇO ATUAL copiado do produto (só produto ativo).
INSERT INTO item_pedido (id_pedido, id_variacao, quantidade, preco_unitario)
SELECT currval(pg_get_serial_sequence('pedido', 'id_pedido')),
       v.id_variacao, :qtd, p.preco
FROM variacao v
JOIN produto  p ON p.id_produto = v.id_produto
WHERE v.id_variacao = :id_variacao AND p.ativo;

-- Passo 4: valor total = soma dos itens.
UPDATE pedido
   SET valor_total = (SELECT SUM(quantidade * preco_unitario)
                        FROM item_pedido
                       WHERE id_pedido = pedido.id_pedido)
 WHERE id_pedido = currval(pg_get_serial_sequence('pedido', 'id_pedido'));

-- Passo 5: registra a forma de pagamento (PIX, CARTAO_CREDITO, CARTAO_DEBITO, BOLETO, DINHEIRO).
INSERT INTO pagamento (id_pedido, forma, valor)
SELECT id_pedido, :forma, valor_total
  FROM pedido
 WHERE id_pedido = currval(pg_get_serial_sequence('pedido', 'id_pedido'));

-- Passo 6: avisa o cliente.
INSERT INTO notificacao (id_usuario, id_pedido, mensagem)
SELECT id_usuario, id_pedido, 'Pedido ' || numero_pedido || ' recebido.'
  FROM pedido
 WHERE id_pedido = currval(pg_get_serial_sequence('pedido', 'id_pedido'));

ROLLBACK;   -- <<< no serviço real, troque por COMMIT


-- =====================================================================
-- 6. [ALTERA DADOS] CANCELAR PEDIDO COM REPOSIÇÃO DE ESTOQUE (UC02)
-- Parâmetros: :numero_pedido (ex.: PED-000001) e :justificativa
-- Só cancela pedido ABERTO ou SEPARADO. A justificativa é obrigatória
-- (constraint do banco). Tudo em um comando só, por segurança.
-- =====================================================================
BEGIN;

-- UM ÚNICO COMANDO faz tudo: cancela, repõe estoque, cancela o pagamento e
-- avisa o cliente. Se o pedido não puder ser cancelado (não existe, ou já
-- está ENVIADO, ENTREGUE ou CANCELADO), NADA é alterado e o comando retorna
-- zero linhas => avise o administrador. Isso evita repor estoque duas vezes
-- se o cancelamento for executado de novo.
-- (data_atualizacao é atualizada sozinha pelo trigger do banco)
WITH cancelado AS (
    UPDATE pedido
       SET status = 'CANCELADO',
           justificativa_cancelamento = :justificativa
     WHERE numero_pedido = :numero_pedido
       AND status IN ('ABERTO', 'SEPARADO')
    RETURNING id_pedido, numero_pedido, id_usuario
),
estoque_reposto AS (
    UPDATE variacao v
       SET quantidade_estoque = v.quantidade_estoque + i.quantidade
      FROM item_pedido i
      JOIN cancelado c ON c.id_pedido = i.id_pedido
     WHERE i.id_variacao = v.id_variacao
    RETURNING v.id_variacao
),
pagamento_cancelado AS (
    UPDATE pagamento
       SET situacao = 'CANCELADO'
     WHERE id_pedido IN (SELECT id_pedido FROM cancelado)
    RETURNING id_pedido
)
INSERT INTO notificacao (id_usuario, id_pedido, mensagem)
SELECT id_usuario, id_pedido, 'Pedido ' || numero_pedido || ' cancelado.'
  FROM cancelado
RETURNING id_pedido, mensagem;

ROLLBACK;   -- <<< no serviço real, troque por COMMIT
