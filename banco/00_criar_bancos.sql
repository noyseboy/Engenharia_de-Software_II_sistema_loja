-- =====================================================================
-- Sistema de Gestão e Vendas para Loja de Roupas
-- Script 00: criação dos dois bancos de dados (PostgreSQL)
-- =====================================================================
-- COMO EXECUTAR
--   1. Conecte-se ao banco padrão "postgres" (e NÃO a loja_*).
--   2. Execute este script. No DBeaver: Alt+X (executar script inteiro).
--      Se o seu cliente rodar tudo em uma única transação, execute cada
--      CREATE DATABASE separadamente (Ctrl+Enter), pois o PostgreSQL não
--      permite criar banco dentro de transação.
--
-- ARQUITETURA
--   Um banco por microsserviço (RNF06 e RNF09). O serviço Cliente não
--   tem banco próprio: ele consome a API do serviço Administrador.
--
-- FUSO HORÁRIO
--   Servidores costumam usar UTC (3 horas à frente de Fortaleza). Sem o
--   ajuste abaixo, um pedido feito às 21h30 seria gravado como 00h30 do
--   dia seguinte e cairia no dia errado no relatório de vendas.
--   Na nuvem (AWS/Azure) este script não é usado: execute só os dois
--   comandos ALTER DATABASE no banco criado, ou configure o fuso no
--   servidor. Vale para conexões abertas DEPOIS do comando.
--
-- PRÓXIMOS PASSOS
--   Conecte em loja_autenticacao  -> execute 01_autenticacao.sql
--   Conecte em loja_administrador -> execute 02_administrador.sql
--
-- PARA RECRIAR DO ZERO (apaga todos os dados!)
--   Conectado em "postgres", execute:
--
--     SELECT pg_terminate_backend(pid) FROM pg_stat_activity
--      WHERE datname IN ('loja_administrador', 'loja_autenticacao')
--        AND pid <> pg_backend_pid();
--     DROP DATABASE IF EXISTS loja_administrador;
--     DROP DATABASE IF EXISTS loja_autenticacao;
--
--   O primeiro comando encerra as conexões abertas (o PostgreSQL não apaga
--   um banco em uso). Depois execute este script novamente.

-- =====================================================================

CREATE DATABASE loja_autenticacao;    -- serviço de Autenticação  (futuro: AWS)
CREATE DATABASE loja_administrador;   -- serviço Administrador    (futuro: Azure)

ALTER DATABASE loja_autenticacao  SET timezone TO 'America/Fortaleza';
ALTER DATABASE loja_administrador SET timezone TO 'America/Fortaleza';
