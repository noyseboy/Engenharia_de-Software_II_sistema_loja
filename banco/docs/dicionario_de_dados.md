# Dicionário de Dados — Sistema de Gestão e Vendas para Loja de Roupas

**Versão:** 1.0 · **SGBD:** PostgreSQL 11 ou superior (desenvolvido na 18.3) · **Responsável:** José Neres

> Este documento descreve **cada tabela, coluna, restrição, índice e regra automática** dos dois bancos. Para o raciocínio por trás das decisões, o guia de cada integrante e o roteiro de testes, veja o `documentacao_banco_de_dados.md`.

São dois bancos independentes, um por microsserviço:

| Banco | Serviço | Nuvem prevista | Tabelas |
|---|---|---|---|
| `loja_autenticacao` | Autenticação | AWS | `usuario` |
| `loja_administrador` | Administrador (o serviço Cliente consome a API dele) | Azure | `categoria`, `produto`, `variacao`, `pedido`, `item_pedido`, `pagamento`, `notificacao` |

O serviço **Cliente não tem banco próprio**.

## Sumário

1. Convenções gerais
2. Relação entre os bancos
3. Banco `loja_autenticacao`
4. Banco `loja_administrador`
5. Regras automáticas do banco (sequência e trigger)
6. Relacionamentos
7. Catálogo de restrições e erros
8. Regras que o banco NÃO garante

---

## 1. Convenções gerais

- **Chaves primárias:** `INTEGER GENERATED ALWAYS AS IDENTITY`. O banco gera o id; o código **nunca** informa.
- **Exclusão lógica:** usuários e produtos não são apagados, apenas marcados com `ativo = FALSE`. Pedidos antigos continuam apontando para o que existiu.
- **Dinheiro:** sempre `NUMERIC(10,2)`. Tipos de ponto flutuante (`float`, `double`) acumulam erros de centavos.
- **Datas:** `TIMESTAMP` (sem fuso) com `CURRENT_TIMESTAMP` como padrão, preenchidas pelo banco. Os dois bancos são configurados com o fuso `America/Fortaleza` (`ALTER DATABASE` no `00_criar_bancos.sql`); na nuvem, o mesmo comando deve ser repetido, senão o servidor grava em UTC (3 horas à frente).
- **Textos obrigatórios** não aceitam valor vazio nem só espaços (restrições `ck_*_nome` etc.), além do `NOT NULL`.
- **Nomes:** minúsculas, sem acento, com `_` entre palavras. Chaves estrangeiras seguem o padrão `id_<tabela>`.
- **Prefixos das restrições e índices:**

| Prefixo | Significado |
|---|---|
| `fk_` | Chave estrangeira (FOREIGN KEY) |
| `uq_` | Unicidade (UNIQUE ou índice único) |
| `ck_` | Regra de validação (CHECK) |
| `ix_` | Índice de desempenho |
| `seq_` | Sequência |
| `fn_` / `trg_` | Função / gatilho (trigger) |

O nome da restrição aparece na mensagem de erro do banco, o que permite à API devolver um aviso específico (ver seção 7).

## 2. Relação entre os bancos

`pedido.id_usuario` e `notificacao.id_usuario` apontam para `loja_autenticacao.usuario.id_usuario`, mas **sem chave estrangeira**, pois o PostgreSQL não cria chaves entre bancos diferentes. A integridade dessa referência é responsabilidade do código: o serviço Administrador deve obter o `id_usuario` do **token validado**, nunca de dados enviados pelo cliente.

---

## 3. Banco `loja_autenticacao`

### Tabela `usuario`

Armazena clientes e administradores. O UML modela `Usuario` com as subclasses `Cliente` e `Administrador`; aqui elas ficam em **uma só tabela**, diferenciadas por `perfil`, para evitar JOINs extras no serviço de autenticação.

| Coluna | Tipo | Nulo? | Padrão | Restrição | Descrição e motivo |
|---|---|---|---|---|---|
| `id_usuario` | INTEGER (identity) | Não | gerado | PRIMARY KEY | Identificador do usuário. Vai dentro do token e é usado como referência pelo outro banco. |
| `nome` | VARCHAR(120) | Não | — | `ck_usuario_nome` | Nome completo. Não pode ser vazio. |
| `cpf` | VARCHAR(11) | Sim | — | `uq_usuario_cpf` (UNIQUE), `ck_usuario_cpf` | Somente dígitos, exatamente 11. Opcional (o cadastro mínimo é e-mail e senha), mas se informado não pode repetir. O UNIQUE aceita vários NULL. |
| `email` | VARCHAR(160) | Não | — | `uq_usuario_email` (índice único sobre `lower(email)`), `ck_usuario_email` | Login do usuário. **Único ignorando maiúsculas e minúsculas**: `Ana@x.com` e `ana@x.com` são a mesma conta. O CHECK exige o formato mínimo `algo@algo` e proíbe espaços. |
| `senha_hash` | VARCHAR(255) | Não | — | NOT NULL | Hash bcrypt da senha (RNF02). Nunca se guarda a senha pura. 255 caracteres cabem folgadamente em qualquer algoritmo de hash. |
| `perfil` | VARCHAR(15) | Não | — | `ck_usuario_perfil` | `CLIENTE` ou `ADMINISTRADOR`. Define o painel de acesso e vai no token. |
| `telefone` | VARCHAR(20) | Sim | — | — | Contato. Texto, pois pode ter DDD, `+55`, hífen. |
| `endereco` | VARCHAR(255) | Sim | — | — | Endereço do cliente (atributo da classe `Cliente`). Nulo para administradores. O endereço de cada entrega é gravado no pedido. |
| `cargo` | VARCHAR(60) | Sim | — | — | Cargo do administrador (atributo da classe `Administrador`). Nulo para clientes. |
| `notificacao_email` | BOOLEAN | Não | TRUE | NOT NULL | Se o cliente quer receber avisos por e-mail (`notificacaoEmail` do UML). |
| `ativo` | BOOLEAN | Não | TRUE | NOT NULL | Exclusão lógica. Usuário desativado não consegue logar, mas o histórico dos pedidos continua válido. |
| `criado_em` | TIMESTAMP | Não | agora | NOT NULL | Data do cadastro, para auditoria. |

**Índices:**

| Índice | Colunas | Para que serve |
|---|---|---|
| `usuario_pkey` | `id_usuario` | Chave primária (automático). |
| `uq_usuario_cpf` | `cpf` | Garante CPF único (automático pelo UNIQUE). |
| `uq_usuario_email` | `lower(email)` | Garante e-mail único sem diferenciar caixa **e** acelera o login. A busca no login deve usar `WHERE lower(email) = lower(:email)`, senão o índice não é aproveitado. |

---

## 4. Banco `loja_administrador`

### Tabela `categoria`

Classifica os produtos (Camisetas, Calças etc.).

| Coluna | Tipo | Nulo? | Padrão | Restrição | Descrição e motivo |
|---|---|---|---|---|---|
| `id_categoria` | INTEGER (identity) | Não | gerado | PRIMARY KEY | Identificador da categoria. |
| `nome` | VARCHAR(80) | Não | — | `ck_categoria_nome`, `uq_categoria_nome` (índice único sobre `lower(nome)`) | Nome exibido. Único ignorando maiúsculas: não existem "Camisetas" e "camisetas" ao mesmo tempo. |

### Tabela `produto`

Item do catálogo, **sem** tamanho e cor (esses estão em `variacao`).

| Coluna | Tipo | Nulo? | Padrão | Restrição | Descrição e motivo |
|---|---|---|---|---|---|
| `id_produto` | INTEGER (identity) | Não | gerado | PRIMARY KEY | Identificador do produto. |
| `id_categoria` | INTEGER | Não | — | `fk_produto_categoria` → `categoria` | Todo produto pertence a uma categoria. A FK impede apontar para categoria inexistente e impede apagar categoria que ainda tem produtos. |
| `nome` | VARCHAR(120) | Não | — | `ck_produto_nome` | Nome exibido no catálogo. Não pode ser vazio. |
| `descricao` | TEXT | Sim | — | — | Texto livre, sem limite fixo. Opcional. |
| `preco` | NUMERIC(10,2) | Não | — | `ck_produto_preco` (>= 0) | Preço atual de venda. NUMERIC evita erro de centavos. O CHECK impede preço negativo. |
| `marca` | VARCHAR(60) | Sim | — | — | Marca do produto. Opcional. |
| `ativo` | BOOLEAN | Não | TRUE | NOT NULL | "Remover" produto = `ativo = FALSE`. Preserva os pedidos antigos que o referenciam (UC04). O catálogo do cliente deve listar só `ativo = TRUE`. |
| `criado_em` | TIMESTAMP | Não | agora | NOT NULL | Data de cadastro. |

**Índices:** `ix_produto_categoria` (listar por categoria) e `ix_produto_ativo` (filtrar o catálogo). O PostgreSQL não cria índice automático em chave estrangeira, por isso foram criados à mão.

### Tabela `variacao`

Combinação produto + tamanho + cor. **É aqui que o estoque é controlado.**

| Coluna | Tipo | Nulo? | Padrão | Restrição | Descrição e motivo |
|---|---|---|---|---|---|
| `id_variacao` | INTEGER (identity) | Não | gerado | PRIMARY KEY | Identificador da variação. É o que o item do pedido referencia. |
| `id_produto` | INTEGER | Não | — | `fk_variacao_produto` → `produto` | Toda variação pertence a um produto. |
| `tamanho` | VARCHAR(10) | Não | — | `ck_variacao_tamanho` | P, M, G, 38, 40... Texto, pois mistura letras e números. Não pode ser vazio. |
| `cor` | VARCHAR(30) | Não | — | `ck_variacao_cor` | Cor da variação. Não pode ser vazia. |
| `quantidade_estoque` | INTEGER | Não | 0 | `ck_variacao_estoque` (>= 0) | Unidades disponíveis. O CHECK impede estoque negativo mesmo com bug no código: o banco recusa a venda da peça que não existe. |

**Unicidade:** `uq_variacao (id_produto, tamanho, cor)`. Impede cadastrar duas vezes a mesma combinação, o que dividiria o estoque em duas linhas. Esse mesmo índice já acelera a busca das variações de um produto (por isso **não** existe `ix_variacao_produto`).

**Reserva de estoque:** feita com `UPDATE ... SET quantidade_estoque = quantidade_estoque - N WHERE id_variacao = X AND quantidade_estoque >= N`. Se afetar 0 linhas, não havia estoque. Isso evita que dois clientes comprem a última peça ao mesmo tempo (exemplo em `extras/consultas.sql`, consulta 5).

### Tabela `pedido`

Cabeçalho do pedido feito pelo cliente.

| Coluna | Tipo | Nulo? | Padrão | Restrição | Descrição e motivo |
|---|---|---|---|---|---|
| `id_pedido` | INTEGER (identity) | Não | gerado | PRIMARY KEY | Identificador interno. |
| `numero_pedido` | VARCHAR(20) | Não | `PED-000001`... (sequência `seq_numero_pedido`) | `uq_pedido_numero` (UNIQUE) | Número mostrado ao cliente (UC01). Gerado pelo banco. Pode haver "buracos" na numeração (ver seção 5). |
| `id_usuario` | INTEGER | Não | — | NOT NULL (sem FK, ver seção 2) | Cliente dono do pedido, referência lógica ao banco de autenticação. |
| `status` | VARCHAR(15) | Não | `ABERTO` | `ck_pedido_status`; trigger `trg_pedido_status` | Etapa do pedido (UC02): `ABERTO`, `SEPARADO`, `ENVIADO`, `ENTREGUE` ou `CANCELADO`. O CHECK impede valores fora da lista; o trigger impede mudanças fora do fluxo (seção 5). |
| `data_pedido` | TIMESTAMP | Não | agora | NOT NULL | Data de criação. Base das consultas de vendas por período. |
| `data_atualizacao` | TIMESTAMP | Não | agora | NOT NULL | Última mudança de status. **Atualizada automaticamente pelo trigger** sempre que o status muda. O código não precisa mexer. |
| `valor_total` | NUMERIC(10,2) | Não | 0 | `ck_pedido_valor` (>= 0) | Soma dos itens, calculada pelo serviço. Guardada para o relatório não recalcular todo o histórico. |
| `endereco_entrega` | VARCHAR(255) | Não | — | `ck_pedido_endereco` | Endereço informado na compra. Fica no pedido, pois o cliente pode entregar em endereços diferentes e o histórico não pode mudar. Não pode ser vazio. |
| `justificativa_cancelamento` | TEXT | Sim | — | `ck_pedido_justificativa` | Motivo do cancelamento. Só é obrigatório quando o status é `CANCELADO`: o CHECK recusa cancelar sem justificativa (regra do UC02). |

**Índices:** `ix_pedido_status` (pedidos por status), `ix_pedido_data` (vendas por período) e `ix_pedido_usuario` (pedidos de um cliente). O `uq_pedido_numero` já indexa o número do pedido.

### Tabela `item_pedido`

Cada linha é uma variação comprada em um pedido.

| Coluna | Tipo | Nulo? | Padrão | Restrição | Descrição e motivo |
|---|---|---|---|---|---|
| `id_item` | INTEGER (identity) | Não | gerado | PRIMARY KEY | Identificador do item. |
| `id_pedido` | INTEGER | Não | — | `fk_item_pedido` → `pedido` | Pedido a que o item pertence. |
| `id_variacao` | INTEGER | Não | — | `fk_item_variacao` → `variacao` | Produto + tamanho + cor comprados. Aponta para a variação (e não para o produto) para o estoque ser baixado e reposto na linha certa. |
| `quantidade` | INTEGER | Não | — | `ck_item_quantidade` (> 0) | Unidades compradas. Zero ou negativo não faz sentido. |
| `preco_unitario` | NUMERIC(10,2) | Não | — | `ck_item_preco` (>= 0) | **Cópia do preço do produto no momento da compra.** Se o preço mudar depois, o pedido antigo e os relatórios continuam corretos. |

**Unicidade:** `uq_item_pedido (id_pedido, id_variacao)`. A mesma variação não aparece em duas linhas do mesmo pedido; o código deve somar a quantidade. Esse índice já acelera a busca dos itens de um pedido (por isso **não** existe `ix_item_pedido`).

**Índice:** `ix_item_variacao` (produtos mais vendidos).

### Tabela `pagamento`

Apenas **registra** a forma de pagamento (não há integração com operadoras, conforme o escopo).

| Coluna | Tipo | Nulo? | Padrão | Restrição | Descrição e motivo |
|---|---|---|---|---|---|
| `id_pagamento` | INTEGER (identity) | Não | gerado | PRIMARY KEY | Identificador do pagamento. |
| `id_pedido` | INTEGER | Não | — | `fk_pagamento_pedido` → `pedido`, `uq_pagamento_pedido` (UNIQUE) | Pedido pago. O UNIQUE impõe a relação 1 pedido : 1 pagamento do UML. |
| `forma` | VARCHAR(20) | Não | — | `ck_pagamento_forma` | `PIX`, `CARTAO_CREDITO`, `CARTAO_DEBITO`, `BOLETO` ou `DINHEIRO`. A lista pode ser ampliada alterando o CHECK. |
| `valor` | NUMERIC(10,2) | Não | — | `ck_pagamento_valor` (>= 0) | Valor registrado (igual ao `valor_total` do pedido). |
| `situacao` | VARCHAR(15) | Não | `PENDENTE` | `ck_pagamento_situacao` | `PENDENTE`, `PAGO` ou `CANCELADO`. Como não há operadora, quem altera é o administrador. |

### Tabela `notificacao`

Avisos ao cliente sobre mudanças de status (RF08).

| Coluna | Tipo | Nulo? | Padrão | Restrição | Descrição e motivo |
|---|---|---|---|---|---|
| `id_notificacao` | INTEGER (identity) | Não | gerado | PRIMARY KEY | Identificador do aviso. |
| `id_usuario` | INTEGER | Não | — | NOT NULL (sem FK, ver seção 2) | Cliente que recebe o aviso. |
| `id_pedido` | INTEGER | Sim | — | `fk_notificacao_pedido` → `pedido` | Pedido a que o aviso se refere. Opcional, para permitir avisos que não sejam de pedido no futuro. |
| `mensagem` | VARCHAR(255) | Não | — | `ck_notificacao_mensagem` | Texto exibido ao cliente. Não pode ser vazio. |
| `data_envio` | TIMESTAMP | Não | agora | NOT NULL | Quando o aviso foi gerado. |
| `lida` | BOOLEAN | Não | FALSE | NOT NULL | Se o cliente já viu o aviso. |

**Índices:** `ix_notificacao_usuario (id_usuario, lida)`, para buscar rápido os avisos não lidos de um cliente, e `ix_notificacao_pedido (id_pedido)`, para a chave estrangeira.

### Resumo de todos os índices do banco `loja_administrador`

| Índice | Tabela | Colunas | Origem |
|---|---|---|---|
| `*_pkey` (um por tabela) | todas | `id_*` | Automático (chave primária) |
| `uq_categoria_nome` | `categoria` | `lower(nome)` | Criado à mão |
| `uq_variacao` | `variacao` | `id_produto, tamanho, cor` | Automático (UNIQUE) |
| `uq_pedido_numero` | `pedido` | `numero_pedido` | Automático (UNIQUE) |
| `uq_item_pedido` | `item_pedido` | `id_pedido, id_variacao` | Automático (UNIQUE) |
| `uq_pagamento_pedido` | `pagamento` | `id_pedido` | Automático (UNIQUE) |
| `ix_produto_categoria` | `produto` | `id_categoria` | Criado à mão |
| `ix_produto_ativo` | `produto` | `ativo` | Criado à mão |
| `ix_item_variacao` | `item_pedido` | `id_variacao` | Criado à mão |
| `ix_pedido_status` | `pedido` | `status` | Criado à mão |
| `ix_pedido_data` | `pedido` | `data_pedido` | Criado à mão |
| `ix_pedido_usuario` | `pedido` | `id_usuario` | Criado à mão |
| `ix_notificacao_usuario` | `notificacao` | `id_usuario, lida` | Criado à mão |
| `ix_notificacao_pedido` | `notificacao` | `id_pedido` | Criado à mão |

---

## 5. Regras automáticas do banco (sequência e trigger)

### Sequência `seq_numero_pedido`

Gera o número mostrado ao cliente: `PED-000001`, `PED-000002`... O padrão da coluna `pedido.numero_pedido` chama a sequência e formata com 6 dígitos.

**Atenção:** a sequência **não volta atrás** quando uma transação sofre `ROLLBACK`. Se um pedido for desfeito, o número que ele consumiu fica perdido e a numeração terá um "buraco" (por exemplo, de `PED-000010` para `PED-000012`). Isso é normal e esperado; o número continua único.

### Função `fn_pedido_valida_status()` e trigger `trg_pedido_status`

O trigger roda **antes** de cada `UPDATE` da coluna `status` da tabela `pedido` e faz duas coisas:

1. **Valida o fluxo.** Só aceita as mudanças da tabela abaixo. Qualquer outra gera o erro `23514` (`check_violation`) com a restrição `ck_pedido_transicao_status`.
2. **Atualiza `data_atualizacao`** com o horário atual (apenas quando o status realmente muda).

**Matriz de transições** (verificada com as 20 combinações possíveis: 5 permitidas e 15 recusadas):

| Status atual | Pode ir para |
|---|---|
| `ABERTO` | `SEPARADO`, `CANCELADO` |
| `SEPARADO` | `ENVIADO`, `CANCELADO` |
| `ENVIADO` | `ENTREGUE` |
| `ENTREGUE` | *(nenhum, status final)* |
| `CANCELADO` | *(nenhum, status final)* |

Consequências práticas:

- **Só se cancela pedido `ABERTO` ou `SEPARADO`.** Pedido já enviado não cancela (a reposição de estoque de algo que já saiu da loja não faz sentido).
- Não é possível pular etapas (de `ABERTO` direto para `ENTREGUE`) nem voltar (de `ENTREGUE` para `ABERTO`).
- O trigger **não** atua na criação do pedido (`INSERT`): um pedido nasce `ABERTO` por padrão.
- Para permitir cancelar também pedido `ENVIADO`, basta acrescentar `'CANCELADO'` na linha do `ENVIADO` dentro da função (está indicado em comentário no script `02_administrador.sql`).

---

## 6. Relacionamentos

| Origem | Destino | Cardinalidade | Observação |
|---|---|---|---|
| `categoria` | `produto` | 1 : N | Uma categoria tem vários produtos. |
| `produto` | `variacao` | 1 : N | Um produto tem várias combinações de tamanho e cor. |
| `pedido` | `item_pedido` | 1 : N | Um pedido tem um ou mais itens (a regra "pelo menos um" é do código). |
| `variacao` | `item_pedido` | 1 : N | Uma variação pode aparecer em vários pedidos. |
| `pedido` | `pagamento` | 1 : 1 | Garantido por `uq_pagamento_pedido`. |
| `pedido` | `notificacao` | 1 : N | Um pedido pode gerar vários avisos. |
| `usuario` (outro banco) | `pedido`, `notificacao` | 1 : N | Referência lógica, sem FK. |

---

## 7. Catálogo de restrições e erros

Quando o banco recusa uma operação, o driver devolve uma exceção com o código **SQLSTATE** e o **nome da restrição**. A tabela abaixo traz todas, com uma mensagem sugerida para a API.

Códigos: `23505` = valor duplicado · `23514` = violou uma regra (CHECK) · `23503` = chave estrangeira · `23502` = campo obrigatório vazio.

### Banco `loja_autenticacao`

| Restrição | Código | Regra | Mensagem sugerida |
|---|---|---|---|
| `uq_usuario_email` | 23505 | E-mail único (ignora maiúsculas) | "E-mail já cadastrado." |
| `uq_usuario_cpf` | 23505 | CPF único | "CPF já cadastrado." |
| `ck_usuario_email` | 23514 | Formato mínimo `algo@algo`, sem espaços | "E-mail inválido." |
| `ck_usuario_cpf` | 23514 | Exatamente 11 dígitos | "CPF deve ter 11 números." |
| `ck_usuario_nome` | 23514 | Nome não vazio | "Informe o nome." |
| `ck_usuario_perfil` | 23514 | `CLIENTE` ou `ADMINISTRADOR` | "Perfil inválido." |

### Banco `loja_administrador`

| Restrição | Código | Regra | Mensagem sugerida |
|---|---|---|---|
| `uq_categoria_nome` | 23505 | Categoria única (ignora maiúsculas) | "Categoria já existe." |
| `ck_categoria_nome` | 23514 | Nome não vazio | "Informe o nome da categoria." |
| `fk_produto_categoria` | 23503 | Categoria precisa existir; categoria com produtos não se apaga | "Categoria inexistente ou em uso." |
| `ck_produto_nome` | 23514 | Nome não vazio | "Informe o nome do produto." |
| `ck_produto_preco` | 23514 | Preço >= 0 | "Preço inválido." |
| `fk_variacao_produto` | 23503 | Produto precisa existir | "Produto inexistente." |
| `ck_variacao_tamanho` / `ck_variacao_cor` | 23514 | Não vazios | "Informe tamanho e cor." |
| `ck_variacao_estoque` | 23514 | Estoque >= 0 | "Estoque insuficiente." |
| `uq_variacao` | 23505 | Produto + tamanho + cor únicos | "Esta variação já existe." |
| `uq_pedido_numero` | 23505 | Número do pedido único | *(erro interno, não deve ocorrer)* |
| `ck_pedido_status` | 23514 | Status na lista | "Status inválido." |
| `ck_pedido_transicao_status` *(trigger)* | 23514 | Mudança de status fora do fluxo | "Não é possível mudar o pedido para este status." |
| `ck_pedido_justificativa` | 23514 | Cancelado exige justificativa | "Informe a justificativa do cancelamento." |
| `ck_pedido_valor` | 23514 | Valor total >= 0 | *(erro interno)* |
| `ck_pedido_endereco` | 23514 | Endereço não vazio | "Informe o endereço de entrega." |
| `fk_item_pedido` | 23503 | Pedido precisa existir; pedido com itens não se apaga | "Pedido inexistente ou com itens." |
| `fk_item_variacao` | 23503 | Variação precisa existir | "Produto, tamanho ou cor inexistente." |
| `ck_item_quantidade` | 23514 | Quantidade > 0 | "Quantidade inválida." |
| `ck_item_preco` | 23514 | Preço >= 0 | *(erro interno)* |
| `uq_item_pedido` | 23505 | Mesma variação não repete no pedido | *(erro interno: somar a quantidade)* |
| `fk_pagamento_pedido` | 23503 | Pedido precisa existir | *(erro interno)* |
| `uq_pagamento_pedido` | 23505 | Um pagamento por pedido | "Pedido já possui pagamento." |
| `ck_pagamento_forma` | 23514 | Forma na lista | "Forma de pagamento inválida." |
| `ck_pagamento_valor` | 23514 | Valor >= 0 | *(erro interno)* |
| `ck_pagamento_situacao` | 23514 | Situação na lista | "Situação de pagamento inválida." |
| `fk_notificacao_pedido` | 23503 | Pedido precisa existir | *(erro interno)* |
| `ck_notificacao_mensagem` | 23514 | Mensagem não vazia | *(erro interno)* |

---

## 8. Regras que o banco NÃO garante (responsabilidade do código)

A lista completa (o que o banco garante e o que fica por conta do código) está na **documentação da equipe, seção 8**: [`documentacao_banco_de_dados.md`](documentacao_banco_de_dados.md).
