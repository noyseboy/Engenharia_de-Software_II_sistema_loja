-- =====================================================================
-- Banco: loja_autenticacao   (serviço de Autenticação - futuro: AWS)
-- Script 01: estrutura da tabela de usuários + carga inicial
-- =====================================================================
-- COMO EXECUTAR
--   1. Execute antes o 00_criar_bancos.sql (conectado ao "postgres").
--   2. Conecte-se ao banco loja_autenticacao (confira na barra do DBeaver:
--      public@loja_autenticacao) e execute este script inteiro (Alt+X).
--   3. Rode somente em banco vazio. Para refazer, recrie o banco.
--      Se der erro no meio, execute  ROLLBACK;  corrija e rode de novo.
--
-- DONO DOS DADOS
--   Somente o serviço de Autenticação lê e escreve neste banco.
--   Os demais serviços recebem o id_usuario pelo token.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- 1. ESTRUTURA
-- ---------------------------------------------------------------------

-- No UML, Usuario é generalizado em Cliente e Administrador. Aqui as três
-- classes ficam em uma só tabela, diferenciadas pela coluna "perfil".
CREATE TABLE usuario (
    id_usuario         INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nome               VARCHAR(120) NOT NULL,
    cpf                VARCHAR(11),                         -- somente dígitos (opcional)
    email              VARCHAR(160) NOT NULL,
    senha_hash         VARCHAR(255) NOT NULL,               -- NUNCA guardar senha pura (bcrypt)
    perfil             VARCHAR(15)  NOT NULL,
    telefone           VARCHAR(20),
    endereco           VARCHAR(255),                        -- só cliente
    cargo              VARCHAR(60),                         -- só administrador
    notificacao_email  BOOLEAN      NOT NULL DEFAULT TRUE,
    ativo              BOOLEAN      NOT NULL DEFAULT TRUE,
    criado_em          TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_usuario_cpf    UNIQUE (cpf),              -- aceita vários NULL
    CONSTRAINT ck_usuario_perfil CHECK (perfil IN ('CLIENTE', 'ADMINISTRADOR')),
    CONSTRAINT ck_usuario_nome   CHECK (length(btrim(nome)) > 0),
    CONSTRAINT ck_usuario_cpf    CHECK (cpf IS NULL OR cpf ~ '^[0-9]{11}$'),
    CONSTRAINT ck_usuario_email  CHECK (email ~ '^[^@[:space:]]+@[^@[:space:]]+$')
);

-- E-mail único IGNORANDO maiúsculas/minúsculas: "Ana@x.com" e "ana@x.com"
-- são a mesma conta. Este índice também acelera o login.
-- ATENÇÃO (Júlio): no login, buscar com  WHERE lower(email) = lower(:email)
CREATE UNIQUE INDEX uq_usuario_email ON usuario (lower(email));

-- ---------------------------------------------------------------------
-- 2. COMENTÁRIOS (aparecem no DBeaver ao passar o mouse sobre a coluna)
-- ---------------------------------------------------------------------

COMMENT ON TABLE  usuario                   IS 'Clientes e administradores (generalização do UML em uma tabela).';
COMMENT ON COLUMN usuario.id_usuario        IS 'Gerado pelo banco. Vai no token (sub) e é referenciado, sem FK, pelo banco loja_administrador.';
COMMENT ON COLUMN usuario.cpf               IS 'Somente 11 dígitos, opcional. Único quando informado.';
COMMENT ON COLUMN usuario.email             IS 'Login do usuário. Único ignorando maiúsculas (índice uq_usuario_email).';
COMMENT ON COLUMN usuario.senha_hash        IS 'Hash bcrypt gerado pelo serviço. Nunca a senha pura. Nunca devolver em respostas da API.';
COMMENT ON COLUMN usuario.perfil            IS 'CLIENTE ou ADMINISTRADOR. Define o painel de destino e vai dentro do token.';
COMMENT ON COLUMN usuario.endereco          IS 'Endereço do cliente (classe Cliente do UML). O endereço de cada entrega fica no pedido.';
COMMENT ON COLUMN usuario.cargo             IS 'Cargo do administrador (classe Administrador do UML).';
COMMENT ON COLUMN usuario.notificacao_email IS 'Preferência do cliente por avisos por e-mail (notificacaoEmail do UML).';
COMMENT ON COLUMN usuario.ativo             IS 'Exclusão lógica: não apagar usuário, apenas desativar.';

-- ---------------------------------------------------------------------
-- 3. CARGA INICIAL
-- ---------------------------------------------------------------------
-- Administrador inicial. Fica comentado até o Júlio gerar o hash bcrypt de
-- uma senha TEMPORÁRIA de desenvolvimento (exemplo em Python:
--   import bcrypt; print(bcrypt.hashpw(b"senha-temporaria", bcrypt.gensalt()).decode()) ).
-- Depois, remova os "--", cole o hash no lugar indicado e execute só este INSERT.
-- Nunca coloque no repositório o hash de uma senha real.

-- INSERT INTO usuario (nome, email, senha_hash, perfil, cargo)
-- VALUES ('Administrador da Loja', 'admin@loja.com', 'COLE_AQUI_O_HASH_BCRYPT', 'ADMINISTRADOR', 'Proprietário');

COMMIT;
