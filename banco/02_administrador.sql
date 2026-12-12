-- =====================================================================
-- Banco: loja_administrador   (serviço Administrador - futuro: Azure)
-- Script 02: estrutura completa + regras de status + carga inicial
-- =====================================================================
-- COMO EXECUTAR
--   1. Execute antes o 00_criar_bancos.sql (conectado ao "postgres").
--   2. Conecte-se ao banco loja_administrador (confira na barra do DBeaver:
--      public@loja_administrador) e execute este script inteiro (Alt+X).
--   3. Rode somente em banco vazio. Para refazer, recrie o banco.
--      Se der erro no meio, execute  ROLLBACK;  corrija e rode de novo.
--   4. Requer PostgreSQL 11 ou superior. Salve o arquivo em UTF-8.
--
-- DONO DOS DADOS
--   Somente o serviço Administrador lê e escreve neste banco. O serviço
--   Cliente acessa estes dados pela API do Administrador.
--
-- REFERÊNCIA A OUTRO BANCO
--   pedido.id_usuario e notificacao.id_usuario apontam para
--   loja_autenticacao.usuario SEM chave estrangeira (bancos diferentes).
--   O id_usuario deve vir sempre do token já validado.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- 1. CATÁLOGO: categoria, produto, variacao
-- ---------------------------------------------------------------------

CREATE TABLE categoria (
    id_categoria  INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nome          VARCHAR(80) NOT NULL,
    CONSTRAINT ck_categoria_nome CHECK (length(btrim(nome)) > 0)
);

-- Nome único ignorando maiúsculas: "Camisetas" e "camisetas" são a mesma categoria.
CREATE UNIQUE INDEX uq_categoria_nome ON categoria (lower(nome));

CREATE TABLE produto (
    id_produto    INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_categoria  INTEGER       NOT NULL,
    nome          VARCHAR(120)  NOT NULL,
    descricao     TEXT,
    preco         NUMERIC(10,2) NOT NULL,                  -- nunca usar float para dinheiro
    marca         VARCHAR(60),
    ativo         BOOLEAN       NOT NULL DEFAULT TRUE,     -- "remover" = ativo = FALSE
    criado_em     TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_produto_categoria FOREIGN KEY (id_categoria) REFERENCES categoria (id_categoria),
    CONSTRAINT ck_produto_nome      CHECK (length(btrim(nome)) > 0),
    CONSTRAINT ck_produto_preco     CHECK (preco >= 0)
);

CREATE TABLE variacao (
    id_variacao         INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_produto          INTEGER     NOT NULL,
    tamanho             VARCHAR(10) NOT NULL,              -- P, M, G, 38, 40...
    cor                 VARCHAR(30) NOT NULL,
    quantidade_estoque  INTEGER     NOT NULL DEFAULT 0,
    CONSTRAINT fk_variacao_produto  FOREIGN KEY (id_produto) REFERENCES produto (id_produto),
    CONSTRAINT ck_variacao_tamanho  CHECK (length(btrim(tamanho)) > 0),
    CONSTRAINT ck_variacao_cor      CHECK (length(btrim(cor)) > 0),
    CONSTRAINT ck_variacao_estoque  CHECK (quantidade_estoque >= 0),   -- impede estoque negativo
    CONSTRAINT uq_variacao          UNIQUE (id_produto, tamanho, cor)  -- sem variação duplicada
);

-- ---------------------------------------------------------------------
-- 2. PEDIDOS: pedido, item_pedido, pagamento, notificacao
-- ---------------------------------------------------------------------

-- Número do pedido gerado pelo próprio banco: PED-000001, PED-000002...
-- Obs.: se uma transação sofrer ROLLBACK, o número consumido não volta,
-- então pode haver "buracos" na numeração. Isso é normal.
CREATE SEQUENCE seq_numero_pedido START 1;

CREATE TABLE pedido (
    id_pedido                   INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    numero_pedido               VARCHAR(20)   NOT NULL
                                DEFAULT ('PED-' || to_char(nextval('seq_numero_pedido'), 'FM000000')),
    id_usuario                  INTEGER       NOT NULL,    -- SEM FK: usuário está em loja_autenticacao
    status                      VARCHAR(15)   NOT NULL DEFAULT 'ABERTO',
    data_pedido                 TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    data_atualizacao            TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    valor_total                 NUMERIC(10,2) NOT NULL DEFAULT 0,
    endereco_entrega            VARCHAR(255)  NOT NULL,
    justificativa_cancelamento  TEXT,
    CONSTRAINT uq_pedido_numero   UNIQUE (numero_pedido),
    CONSTRAINT ck_pedido_status   CHECK (status IN ('ABERTO','SEPARADO','ENVIADO','ENTREGUE','CANCELADO')),
    CONSTRAINT ck_pedido_valor    CHECK (valor_total >= 0),
    CONSTRAINT ck_pedido_endereco CHECK (length(btrim(endereco_entrega)) > 0),
    -- cancelar exige justificativa (UC02)
    CONSTRAINT ck_pedido_justificativa CHECK (
        status <> 'CANCELADO'
        OR (justificativa_cancelamento IS NOT NULL AND length(btrim(justificativa_cancelamento)) > 0)
    )
);

-- A sequência passa a pertencer à coluna: se a tabela for apagada, ela vai junto.
ALTER SEQUENCE seq_numero_pedido OWNED BY pedido.numero_pedido;

CREATE TABLE item_pedido (
    id_item         INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_pedido       INTEGER       NOT NULL,
    id_variacao     INTEGER       NOT NULL,
    quantidade      INTEGER       NOT NULL,
    preco_unitario  NUMERIC(10,2) NOT NULL,                -- copiado do produto no momento da compra
    CONSTRAINT fk_item_pedido   FOREIGN KEY (id_pedido)   REFERENCES pedido (id_pedido),
    CONSTRAINT fk_item_variacao FOREIGN KEY (id_variacao) REFERENCES variacao (id_variacao),
    CONSTRAINT ck_item_quantidade CHECK (quantidade > 0),
    CONSTRAINT ck_item_preco      CHECK (preco_unitario >= 0),
    CONSTRAINT uq_item_pedido     UNIQUE (id_pedido, id_variacao)   -- mesma variação não se repete no pedido
);

CREATE TABLE pagamento (
    id_pagamento  INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_pedido     INTEGER       NOT NULL,
    forma         VARCHAR(20)   NOT NULL,
    valor         NUMERIC(10,2) NOT NULL,
    situacao      VARCHAR(15)   NOT NULL DEFAULT 'PENDENTE',
    CONSTRAINT fk_pagamento_pedido   FOREIGN KEY (id_pedido) REFERENCES pedido (id_pedido),
    CONSTRAINT uq_pagamento_pedido   UNIQUE (id_pedido),            -- 1 pedido : 1 pagamento
    CONSTRAINT ck_pagamento_forma    CHECK (forma IN ('PIX','CARTAO_CREDITO','CARTAO_DEBITO','BOLETO','DINHEIRO')),
    CONSTRAINT ck_pagamento_valor    CHECK (valor >= 0),
    CONSTRAINT ck_pagamento_situacao CHECK (situacao IN ('PENDENTE','PAGO','CANCELADO'))
);

CREATE TABLE notificacao (
    id_notificacao  INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_usuario      INTEGER      NOT NULL,                 -- SEM FK: usuário está em loja_autenticacao
    id_pedido       INTEGER,
    mensagem        VARCHAR(255) NOT NULL,
    data_envio      TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    lida            BOOLEAN      NOT NULL DEFAULT FALSE,
    CONSTRAINT fk_notificacao_pedido    FOREIGN KEY (id_pedido) REFERENCES pedido (id_pedido),
    CONSTRAINT ck_notificacao_mensagem  CHECK (length(btrim(mensagem)) > 0)
);

-- ---------------------------------------------------------------------
-- 3. REGRAS DO FLUXO DE STATUS (trigger)
-- ---------------------------------------------------------------------
-- Fluxo permitido:
--   ABERTO   -> SEPARADO | CANCELADO
--   SEPARADO -> ENVIADO  | CANCELADO
--   ENVIADO  -> ENTREGUE
--   ENTREGUE e CANCELADO são finais.
-- Além de validar, o banco atualiza data_atualizacao sozinho.
-- Mudança proibida => erro 23514 (check_violation), constraint
-- "ck_pedido_transicao_status".
-- Para permitir cancelar também pedido ENVIADO, acrescente 'CANCELADO'
-- na linha do ENVIADO abaixo.

CREATE FUNCTION fn_pedido_valida_status() RETURNS trigger AS $$
BEGIN
    IF NEW.status IS DISTINCT FROM OLD.status THEN
        IF NOT (
               (OLD.status = 'ABERTO'   AND NEW.status IN ('SEPARADO', 'CANCELADO'))
            OR (OLD.status = 'SEPARADO' AND NEW.status IN ('ENVIADO',  'CANCELADO'))
            OR (OLD.status = 'ENVIADO'  AND NEW.status IN ('ENTREGUE'))
        ) THEN
            RAISE EXCEPTION 'Mudança de status não permitida: % -> %', OLD.status, NEW.status
                USING ERRCODE = 'check_violation',
                      CONSTRAINT = 'ck_pedido_transicao_status';
        END IF;
        NEW.data_atualizacao := CURRENT_TIMESTAMP;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_pedido_status
    BEFORE UPDATE OF status ON pedido
    FOR EACH ROW EXECUTE FUNCTION fn_pedido_valida_status();

-- ---------------------------------------------------------------------
-- 4. ÍNDICES DE APOIO
-- ---------------------------------------------------------------------
-- O PostgreSQL não cria índice automático em chave estrangeira.
-- Já têm índice pelas restrições UNIQUE (não criar de novo):
--   variacao.id_produto      (uq_variacao)
--   item_pedido.id_pedido    (uq_item_pedido)
--   pagamento.id_pedido      (uq_pagamento_pedido)

CREATE INDEX ix_produto_categoria   ON produto (id_categoria);
CREATE INDEX ix_produto_ativo       ON produto (ativo);                 -- filtro do catálogo
CREATE INDEX ix_item_variacao       ON item_pedido (id_variacao);       -- produtos mais vendidos
CREATE INDEX ix_pedido_status       ON pedido (status);                 -- pedidos por status
CREATE INDEX ix_pedido_data         ON pedido (data_pedido);            -- vendas por período
CREATE INDEX ix_pedido_usuario      ON pedido (id_usuario);             -- "meus pedidos" do cliente
CREATE INDEX ix_notificacao_usuario ON notificacao (id_usuario, lida);  -- avisos não lidos
CREATE INDEX ix_notificacao_pedido  ON notificacao (id_pedido);

-- ---------------------------------------------------------------------
-- 5. COMENTÁRIOS (aparecem no DBeaver)
-- ---------------------------------------------------------------------

COMMENT ON TABLE  produto                IS 'Produto do catálogo. Remoção é lógica (ativo), para preservar o histórico de pedidos.';
COMMENT ON TABLE  variacao               IS 'Combinação produto + tamanho + cor. O estoque é controlado AQUI.';
COMMENT ON COLUMN variacao.quantidade_estoque IS 'Alterar só com UPDATE condicional dentro de transação (ver consultas.sql).';
COMMENT ON TABLE  pedido                 IS 'Pedido do cliente. id_usuario é referência lógica ao banco de autenticação (sem FK).';
COMMENT ON COLUMN pedido.numero_pedido   IS 'Gerado automaticamente pelo banco (PED-000001).';
COMMENT ON COLUMN pedido.data_atualizacao IS 'Atualizada automaticamente pelo trigger quando o status muda.';
COMMENT ON COLUMN pedido.valor_total     IS 'Soma dos itens, calculada pelo serviço na mesma transação do pedido.';
COMMENT ON TABLE  item_pedido            IS 'Itens do pedido. preco_unitario preserva o preço da época da compra.';
COMMENT ON TABLE  pagamento              IS 'Apenas registro da forma de pagamento (sem integração com operadoras).';
COMMENT ON TABLE  notificacao            IS 'Avisos de mudança de status ao cliente.';
COMMENT ON FUNCTION fn_pedido_valida_status() IS 'Valida o fluxo de status do pedido e atualiza data_atualizacao.';

-- ---------------------------------------------------------------------
-- 6. CARGA INICIAL (catálogo de exemplo)
-- ---------------------------------------------------------------------
-- Os vínculos são feitos pelo NOME, sem depender dos números dos ids.

INSERT INTO categoria (nome) VALUES ('Camisetas'), ('Calças'), ('Vestidos'), ('Acessórios');

INSERT INTO produto (id_categoria, nome, descricao, preco, marca)
SELECT c.id_categoria, v.nome, v.descricao, v.preco, v.marca
FROM (VALUES
    ('Camisetas', 'Camiseta Básica Algodão', 'Camiseta lisa 100% algodão', 49.90,  'Marca A'),
    ('Calças',    'Calça Jeans Slim',        'Calça jeans com elastano',   139.90, 'Marca B'),
    ('Vestidos',  'Vestido Midi Floral',     'Vestido leve para o verão',  159.90, 'Marca C')
) AS v(categoria, nome, descricao, preco, marca)
JOIN categoria c ON c.nome = v.categoria;

INSERT INTO variacao (id_produto, tamanho, cor, quantidade_estoque)
SELECT p.id_produto, v.tamanho, v.cor, v.qtd
FROM (VALUES
    ('Camiseta Básica Algodão', 'P',  'Branco', 10),
    ('Camiseta Básica Algodão', 'M',  'Branco', 15),
    ('Camiseta Básica Algodão', 'G',  'Branco',  8),
    ('Camiseta Básica Algodão', 'M',  'Preto',  12),
    ('Camiseta Básica Algodão', 'G',  'Preto',   6),
    ('Calça Jeans Slim',        '38', 'Azul',    5),
    ('Calça Jeans Slim',        '40', 'Azul',    7),
    ('Calça Jeans Slim',        '42', 'Azul',    4),
    ('Vestido Midi Floral',     'P',  'Floral',  3),
    ('Vestido Midi Floral',     'M',  'Floral',  5)
) AS v(produto, tamanho, cor, qtd)
JOIN produto p ON p.nome = v.produto;

COMMIT;

-- ---------------------------------------------------------------------
-- 7. CONFERÊNCIA (opcional): deve mostrar 4 categorias, 3 produtos, 10 variações
-- ---------------------------------------------------------------------
SELECT (SELECT COUNT(*) FROM categoria) AS categorias,
       (SELECT COUNT(*) FROM produto)   AS produtos,
       (SELECT COUNT(*) FROM variacao)  AS variacoes;
