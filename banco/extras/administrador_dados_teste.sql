-- =====================================================================
-- Banco: loja_administrador   (SOMENTE AMBIENTE DE DESENVOLVIMENTO)
-- Extra: pedidos de exemplo para testar telas, API e relatórios
-- =====================================================================
-- NÃO EXECUTAR EM PRODUÇÃO (banco real da Azure com clientes de verdade).
--
-- COMO EXECUTAR
--   1. O 02_administrador.sql já deve ter sido executado.
--   2. Conecte-se ao banco loja_administrador e execute este script
--      inteiro (Alt+X). Ele se recusa a rodar duas vezes.
--   3. Se aparecer o erro "Dados de teste já existem", é a trava de
--      segurança: clique em "Parar" e execute  ROLLBACK;  para destravar
--      a conexão.
--
-- O QUE ELE CRIA (todos do cliente FICTÍCIO id_usuario = 9001)
--   PED-A  ABERTO     2x Camiseta Básica M Branco + 1x Calça Jeans 40 Azul
--   PED-B  SEPARADO   1x Camiseta Básica G Branco
--   PED-C  ENTREGUE   1x Vestido Midi Floral P (feito há 10 dias)
--   PED-D  CANCELADO  1x Camiseta Básica G Preto (com justificativa)
--   Os números reais (PED-000001...) são gerados pelo banco.
--
-- COERÊNCIA COM AS REGRAS DO SISTEMA
--   Pedidos que não estão cancelados já "reservaram" estoque: as
--   quantidades deles foram baixadas da tabela variacao, como o serviço
--   fará na prática (UC01). O pedido cancelado não baixa nada.
--
-- COMO LIMPAR
--   Veja a seção 3 no final deste arquivo (devolve o estoque e apaga
--   os pedidos do cliente 9001).
-- =====================================================================

BEGIN;

-- Trava de segurança: não roda duas vezes.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pedido WHERE id_usuario = 9001) THEN
        RAISE EXCEPTION 'Dados de teste já existem (id_usuario 9001). Limpe antes (seção 3).';
    END IF;
END $$;

-- ---------------------------------------------------------------------
-- 1. FUNÇÃO AUXILIAR TEMPORÁRIA (some sozinha ao fechar a conexão)
-- ---------------------------------------------------------------------
-- Cria um pedido completo: cabeçalho, itens (com preço copiado do produto),
-- valor_total, baixa de estoque, pagamento e notificação.

CREATE FUNCTION pg_temp.criar_pedido_teste(
    p_status       TEXT,
    p_dias_atras   INTEGER,
    p_itens        JSONB,
    p_forma        TEXT,
    p_justificativa TEXT DEFAULT NULL
) RETURNS TEXT AS $$
DECLARE
    v_id      INTEGER;
    v_numero  TEXT;
    v_total   NUMERIC(10,2);
    v_data    TIMESTAMP := CURRENT_TIMESTAMP - make_interval(days => p_dias_atras);
BEGIN
    INSERT INTO pedido (id_usuario, status, data_pedido, data_atualizacao,
                        endereco_entrega, justificativa_cancelamento)
    VALUES (9001, p_status, v_data, v_data,
            'Rua de Teste, 123 - Picos/PI', p_justificativa)
    RETURNING id_pedido, numero_pedido INTO v_id, v_numero;

    -- itens: o preço é COPIADO do produto no momento da compra
    INSERT INTO item_pedido (id_pedido, id_variacao, quantidade, preco_unitario)
    SELECT v_id, va.id_variacao, i.qtd, p.preco
    FROM jsonb_to_recordset(p_itens) AS i(produto TEXT, tamanho TEXT, cor TEXT, qtd INTEGER)
    JOIN produto  p  ON p.nome = i.produto
    JOIN variacao va ON va.id_produto = p.id_produto
                    AND va.tamanho = i.tamanho AND va.cor = i.cor;

    SELECT SUM(quantidade * preco_unitario) INTO v_total
    FROM item_pedido WHERE id_pedido = v_id;

    UPDATE pedido SET valor_total = v_total WHERE id_pedido = v_id;

    -- reserva de estoque (pedido cancelado já teve o estoque reposto)
    IF p_status <> 'CANCELADO' THEN
        UPDATE variacao va
           SET quantidade_estoque = va.quantidade_estoque - ip.quantidade
          FROM item_pedido ip
         WHERE ip.id_pedido = v_id AND ip.id_variacao = va.id_variacao;
    END IF;

    INSERT INTO pagamento (id_pedido, forma, valor, situacao)
    VALUES (v_id, p_forma, v_total,
            CASE p_status WHEN 'ENTREGUE'  THEN 'PAGO'
                          WHEN 'CANCELADO' THEN 'CANCELADO'
                          ELSE 'PENDENTE' END);

    INSERT INTO notificacao (id_usuario, id_pedido, mensagem, data_envio, lida)
    VALUES (9001, v_id,
            'Pedido ' || v_numero || ': status ' || p_status, v_data,
            p_status = 'ENTREGUE');

    RETURN v_numero;
END;
$$ LANGUAGE plpgsql;

-- ---------------------------------------------------------------------
-- 2. PEDIDOS DE EXEMPLO
-- ---------------------------------------------------------------------

SELECT pg_temp.criar_pedido_teste('ABERTO', 0,
    '[{"produto":"Camiseta Básica Algodão","tamanho":"M","cor":"Branco","qtd":2},
      {"produto":"Calça Jeans Slim","tamanho":"40","cor":"Azul","qtd":1}]'::jsonb,
    'PIX') AS pedido_a_aberto;

SELECT pg_temp.criar_pedido_teste('SEPARADO', 1,
    '[{"produto":"Camiseta Básica Algodão","tamanho":"G","cor":"Branco","qtd":1}]'::jsonb,
    'CARTAO_CREDITO') AS pedido_b_separado;

SELECT pg_temp.criar_pedido_teste('ENTREGUE', 10,
    '[{"produto":"Vestido Midi Floral","tamanho":"P","cor":"Floral","qtd":1}]'::jsonb,
    'PIX') AS pedido_c_entregue;

SELECT pg_temp.criar_pedido_teste('CANCELADO', 3,
    '[{"produto":"Camiseta Básica Algodão","tamanho":"G","cor":"Preto","qtd":1}]'::jsonb,
    'BOLETO', 'Cliente desistiu da compra') AS pedido_d_cancelado;

DROP FUNCTION pg_temp.criar_pedido_teste(TEXT, INTEGER, JSONB, TEXT, TEXT);

COMMIT;

-- Conferência: deve listar 4 pedidos do cliente 9001
SELECT numero_pedido, status, valor_total, data_pedido::date AS data
FROM pedido WHERE id_usuario = 9001 ORDER BY id_pedido;


-- =====================================================================
-- 3. LIMPEZA (devolve o estoque e apaga os pedidos do cliente 9001)
-- =====================================================================
-- Está comentada para não apagar o que foi criado acima. Para usar:
-- selecione as linhas abaixo, remova o "-- " do início e execute.
-- Só mexe em pedidos do id_usuario 9001 (e nas notificações ligadas a eles).
-- DICA: se você criar pedidos manuais para testar (consultas 5 e 6), use
-- id_usuario = 9001 para que esta limpeza também os remova e o estoque
-- volte ao valor original.

-- BEGIN;
--   -- 1) devolve ao estoque o que os pedidos NÃO cancelados reservaram
--   UPDATE variacao va
--      SET quantidade_estoque = va.quantidade_estoque + s.qtd
--     FROM (SELECT ip.id_variacao, SUM(ip.quantidade) AS qtd
--             FROM item_pedido ip
--             JOIN pedido pe ON pe.id_pedido = ip.id_pedido
--            WHERE pe.id_usuario = 9001 AND pe.status <> 'CANCELADO'
--            GROUP BY ip.id_variacao) s
--    WHERE s.id_variacao = va.id_variacao;
--   -- 2) apaga na ordem certa (filhos antes do pedido)
--   DELETE FROM notificacao WHERE id_usuario = 9001
--      OR id_pedido IN (SELECT id_pedido FROM pedido WHERE id_usuario = 9001);
--   DELETE FROM pagamento   WHERE id_pedido IN (SELECT id_pedido FROM pedido WHERE id_usuario = 9001);
--   DELETE FROM item_pedido WHERE id_pedido IN (SELECT id_pedido FROM pedido WHERE id_usuario = 9001);
--   DELETE FROM pedido      WHERE id_usuario = 9001;
-- COMMIT;


-- =====================================================================
-- 4. TESTES DAS REGRAS DO BANCO (cada comando abaixo DEVE DAR ERRO)
-- =====================================================================
-- Execute um de cada vez (Ctrl+Enter), removendo o "-- ". Se algum NÃO
-- der erro, a regra correspondente não está funcionando.
-- Todos usam o pedido de teste mais antigo do cliente 9001 (o ENTREGUE).

-- 4.1 Estoque negativo -> erro 23514 (ck_variacao_estoque)
--   UPDATE variacao SET quantidade_estoque = -1 WHERE id_variacao = (SELECT MIN(id_variacao) FROM variacao);

-- 4.2 Mesma variação duas vezes no produto -> erro 23505 (uq_variacao)
--   INSERT INTO variacao (id_produto, tamanho, cor, quantidade_estoque)
--   SELECT id_produto, 'M', 'Branco', 1 FROM produto WHERE nome = 'Camiseta Básica Algodão';

-- 4.3 Pedido ENTREGUE voltando para ABERTO -> erro 23514 (ck_pedido_transicao_status)
--   UPDATE pedido SET status = 'ABERTO' WHERE id_usuario = 9001 AND status = 'ENTREGUE';

-- 4.4 Pular etapa: ABERTO direto para ENTREGUE -> erro 23514 (ck_pedido_transicao_status)
--   UPDATE pedido SET status = 'ENTREGUE' WHERE id_usuario = 9001 AND status = 'ABERTO';

-- 4.5 Cancelar SEM justificativa -> erro 23514 (ck_pedido_justificativa)
--   UPDATE pedido SET status = 'CANCELADO' WHERE id_usuario = 9001 AND status = 'ABERTO';

-- 4.6 Item com quantidade zero -> erro 23514 (ck_item_quantidade)
--   UPDATE item_pedido SET quantidade = 0 WHERE id_item = (SELECT MIN(id_item) FROM item_pedido);

-- 4.7 Segundo pagamento para o mesmo pedido -> erro 23505 (uq_pagamento_pedido)
--   INSERT INTO pagamento (id_pedido, forma, valor)
--   SELECT id_pedido, 'PIX', 10 FROM pedido WHERE id_usuario = 9001 LIMIT 1;

-- 4.8 Categoria repetida, mesmo com outra caixa -> erro 23505 (uq_categoria_nome)
--   INSERT INTO categoria (nome) VALUES ('CAMISETAS');

-- 4.9 Apagar pedido que tem itens -> erro 23503 (fk_item_pedido)
--   DELETE FROM pedido WHERE id_usuario = 9001 AND status = 'ENTREGUE';
