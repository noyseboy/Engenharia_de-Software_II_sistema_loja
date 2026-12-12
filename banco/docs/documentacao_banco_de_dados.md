# Banco de Dados — Guia da Equipe
## Sistema de Gestão e Vendas para Loja de Roupas

**Responsável pelo banco:** José Neres · **Versão:** 1.0 · **SGBD:** PostgreSQL 11 ou superior (desenvolvido na 18.3) · **Cliente SQL:** DBeaver

Este documento é o **guia de todos os integrantes** sobre o banco de dados. Ele explica o que existe, como montar na sua máquina, **qual é a sua parte** e o que combinar com o responsável pelo banco. Para consultar o detalhe de cada tabela, coluna, restrição e erro, use o `dicionario_de_dados.md`. Para um resumo dos arquivos e de como começar, use o `README.md`.

## Índice

1. Sobre este material
2. O que existe nos bancos
3. Quem usa o quê
4. Valores fixos e fluxo de status
5. Como montar o banco na sua máquina
6. Guia por integrante (Júlio, Marcos, Tiago, Jonas)
7. Fluxos principais, consultas e dados de teste
8. O que o banco garante e o que fica por conta do código
9. Erros do banco
10. Segurança
11. Próximas etapas e cronograma do banco
12. Como pedir mudanças no banco
13. Decisões da equipe
- Apêndice — Glossário

---

## 1. Sobre este material

### 1.1 Como o banco foi construído

O banco foi projetado e escrito por **José Neres**, a partir do **Projeto de UML** (classes, casos de uso e requisitos) e do **Planejamento Inicial** (escopo, responsabilidades e cronograma). Cada tabela, regra e consulta foi conferida contra esses dois documentos, e os scripts passam por uma bateria de testes que inclui os casos que devem dar erro. O José é o único responsável pelo banco perante a equipe: decisões sobre ele passam por ele (seção 12).

### 1.2 Estado atual

| Item | Situação |
|---|---|
| Modelagem dos dois bancos | Concluída |
| Scripts de criação e carga inicial | Concluídos e testados |
| Regras de proteção (estoque, status, duplicidades) | Implementadas e testadas, inclusive os casos que devem dar erro |
| Consultas de apoio e dados de teste | Prontas (`extras/`) |
| Dicionário de dados | Pronto |
| Bancos na nuvem (AWS e Azure), backup e Docker | **A fazer** (seção 11) |

---

## 2. O que existe nos bancos

São **dois bancos independentes**, um por microsserviço, seguindo os requisitos RNF04 (banco relacional), RNF06 (três microsserviços) e RNF09 (um provedor de nuvem por serviço).

| Banco | Serviço dono | Nuvem prevista | Tabelas |
|---|---|---|---|
| `loja_autenticacao` | Autenticação (Júlio) | AWS | `usuario` |
| `loja_administrador` | Administrador (Marcos) | Azure | `categoria`, `produto`, `variacao`, `pedido`, `item_pedido`, `pagamento`, `notificacao` |

O **serviço Cliente (Tiago) não tem banco próprio**: consome a API do serviço Administrador. Os **usuários** (clientes e administradores) ficam todos no banco de autenticação.

```
Tela de login ───────────► Serviço Autenticação ──► loja_autenticacao (AWS)
                                  │ emite o token
                                  ▼
Tela do administrador ──┐
                        ├──► Serviço Administrador ──► loja_administrador (Azure)
Tela do cliente ► Serviço Cliente ┘   (via API REST)
```

### 2.1 O que cada tabela guarda

| Banco | Tabela | O que guarda |
|---|---|---|
| Autenticação | `usuario` | Clientes e administradores, diferenciados pela coluna `perfil`. Guarda nome, e-mail, hash da senha, CPF opcional, telefone, endereço (cliente), cargo (administrador) e se a conta está ativa. |
| Administrador | `categoria` | Categorias do catálogo (Camisetas, Calças...). |
| | `produto` | O item do catálogo (nome, descrição, preço, marca), sem tamanho nem cor. |
| | `variacao` | Combinação **produto + tamanho + cor**, com a **quantidade em estoque**. É aqui que o estoque é controlado. |
| | `pedido` | Cabeçalho do pedido: número (`PED-000001`), cliente, status, datas, valor total, endereço de entrega e justificativa de cancelamento. |
| | `item_pedido` | Cada variação comprada em um pedido, com a quantidade e o **preço da época da compra**. |
| | `pagamento` | Forma, valor e situação do pagamento do pedido (apenas **registro**, sem operadora). |
| | `notificacao` | Avisos ao cliente sobre mudanças de status do pedido. |

Os diagramas `diagrama_bd_autenticacao.png` e `diagrama_bd_administrador.png` mostram as tabelas e as ligações entre elas.

### 2.2 Dados que já vêm no banco

Ao montar o banco, o `02_administrador.sql` já carrega um catálogo de exemplo: **4 categorias, 3 produtos e 10 variações** (75 unidades no total). Quem desenvolve telas e APIs pode usar esses dados desde o primeiro dia. O banco de autenticação começa **vazio**: o administrador inicial entra quando o Júlio fornecer o hash da senha (seção 6.1).

### 2.3 A ligação entre os dois bancos

`pedido.id_usuario` e `notificacao.id_usuario` referem-se a `usuario.id_usuario`, que está em **outro banco**. O PostgreSQL não cria chave estrangeira entre bancos, então:

- O banco **não** impede gravar um `id_usuario` que não existe: quem garante é o código.
- O serviço Administrador deve pegar o `id_usuario` **do token já validado**, nunca de um campo enviado pelo cliente. Assim ninguém cria pedido em nome de outra pessoa.
- Para mostrar o **nome** do cliente em uma tela de pedidos, o Administrador precisa consultar a API de Autenticação (decisão nº 3, seção 13).

### 2.4 Decisões de modelagem

| Decisão | Motivo |
|---|---|
| **Uma tabela `usuario`** com coluna `perfil` | Os campos específicos são poucos (`endereco`, `cargo`); tabelas separadas só criariam JOINs. |
| **Estoque em `variacao`** | A divergência de estoque acontece por tamanho e cor, então é nessa granularidade que se controla. |
| **Exclusão lógica** (`ativo = FALSE`) | Pedidos antigos continuam apontando para o que existia (UC04). |
| **`preco_unitario` copiado no item** | Mudar o preço do produto não altera pedidos antigos nem relatórios. |
| **Número do pedido gerado pelo banco** | O serviço não precisa criar essa lógica nem evitar repetição. |
| **`NUMERIC(10,2)` para dinheiro** | `float` gera erros de centavos. |
| **Sem tabelas `relatorio` e `token`** (existem no UML) | O relatório é calculado na hora e exportado em PDF; o token é emitido e validado pelo serviço, sem precisar ser gravado. |
| **Fluxo de status validado por trigger** | Impede pular etapas e voltar status, e atualiza `data_atualizacao` sozinho. |
| **Regras de validação no banco** (CHECK, UNIQUE) | Se o código tiver um bug, o banco ainda protege os dados. |
| **Fuso `America/Fortaleza`** | O servidor usa UTC por padrão; sem o ajuste, um pedido das 21h30 cairia no dia seguinte no relatório. |

---

## 3. Quem usa o quê

| Quem | Banco | Tabelas com que mexe | Como acessa |
|---|---|---|---|
| **Júlio** (Autenticação) | `loja_autenticacao` | `usuario` | Direto, com seu usuário de aplicação |
| **Marcos** (Administrador) | `loja_administrador` | Todas as 7 tabelas | Direto, com seu usuário de aplicação |
| **Tiago** (Cliente) | Nenhum | Nenhuma | Pela **API do Marcos** |
| **Jonas** (tela do administrador) | Nenhum | Nenhuma | Pela **API do Marcos** (produtos, pedidos, relatórios) e pela **API do Júlio** (usuários) |
| **José Neres** (banco) | Os dois | Todas | Administrador do PostgreSQL |

Regra geral: **só o serviço dono escreve no seu banco**. Ninguém acessa o banco de outro serviço diretamente; usa a API.

---

## 4. Valores fixos e fluxo de status

Estes são **exatamente** os valores que o banco aceita. Qualquer outro será recusado. Telas e APIs devem usar os mesmos textos (maiúsculas, com `_`, sem acento).

| Campo | Valores aceitos |
|---|---|
| `usuario.perfil` | `CLIENTE`, `ADMINISTRADOR` |
| `pedido.status` | `ABERTO`, `SEPARADO`, `ENVIADO`, `ENTREGUE`, `CANCELADO` |
| `pagamento.forma` | `PIX`, `CARTAO_CREDITO`, `CARTAO_DEBITO`, `BOLETO`, `DINHEIRO` |
| `pagamento.situacao` | `PENDENTE`, `PAGO`, `CANCELADO` |

### Fluxo de status do pedido (validado pelo banco)

```
ABERTO ──► SEPARADO ──► ENVIADO ──► ENTREGUE   (final)
   │           │
   └───────────┴──► CANCELADO                    (final)
```

| Status atual | Pode ir para |
|---|---|
| `ABERTO` | `SEPARADO`, `CANCELADO` |
| `SEPARADO` | `ENVIADO`, `CANCELADO` |
| `ENVIADO` | `ENTREGUE` |
| `ENTREGUE` | *(nenhum)* |
| `CANCELADO` | *(nenhum)* |

Qualquer outra mudança é recusada pelo banco (erro `23514`, restrição `ck_pedido_transicao_status`). Pontos importantes:

- **Só se cancela pedido `ABERTO` ou `SEPARADO`.** A tela deve oferecer o botão "Cancelar" apenas nesses dois status.
- **Cancelar exige justificativa.**
- Não se pula etapa (de `ABERTO` direto para `ENTREGUE`) nem se volta (de `ENTREGUE` para `ABERTO`).
- Ao mudar o status, o banco atualiza `data_atualizacao` **sozinho**.

---

## 5. Como montar o banco na sua máquina

O passo a passo completo (ordem dos scripts, dicas do DBeaver e como recriar do zero) está no **README, seção 3**. Quem precisa de quê:

| Quem | Precisa montar | Scripts |
|---|---|---|
| Júlio | `loja_autenticacao` | `00` e `01` |
| Marcos | `loja_administrador` | `00` e `02` |
| Tiago | Nenhum (usa a API do Marcos) | — |
| Jonas | Opcional: `loja_administrador`, para ver os dados de exemplo | `00` e `02` |
| José | Os dois | `00`, `01` e `02` |

---

## 6. Guia por integrante

### 6.1 Júlio — serviço de autenticação (`loja_autenticacao`)

**Sua parte:** cadastro, login, emissão e validação do token, criptografia de senha, tela de login e cadastro, API de gerenciamento de usuários (Could have), testes de integração e publicação na AWS.

**O que você usa do banco:** somente a tabela `usuario`, que só o seu serviço lê e escreve. O `id_usuario` que o banco gera vai dentro do token e é usado pelos outros serviços como identificador do dono do pedido.

| Coluna | Para que serve no seu serviço |
|---|---|
| `id_usuario` | Gerado pelo banco. Vai no token. |
| `nome`, `email` | Obrigatórios. O nome não pode ser vazio; o e-mail precisa ter o formato `algo@algo`, sem espaços. |
| `cpf` | Opcional, mas único se informado. Exatamente 11 dígitos, sem pontos nem traço. |
| `senha_hash` | Hash bcrypt. **Nunca** a senha pura. |
| `perfil` | `CLIENTE` ou `ADMINISTRADOR`. Define o painel de destino e vai no token. |
| `telefone`, `endereco` | Dados do cliente. Opcionais. |
| `cargo` | Dado do administrador. Opcional. |
| `notificacao_email` | Preferência do cliente (padrão `TRUE`). |
| `ativo` | `FALSE` = conta desativada (padrão `TRUE`). |

**Cadastro (RF04)**

```sql
INSERT INTO usuario (nome, email, senha_hash, perfil, telefone, endereco)
VALUES (:nome, :email, :senha_hash, 'CLIENTE', :telefone, :endereco)
RETURNING id_usuario;
```

- **O `perfil` do cadastro público é sempre `'CLIENTE'`, definido pelo seu código.** Nunca aceite o `perfil` vindo da requisição, senão qualquer pessoa se cadastra como administrador.
- Remova espaços nas pontas do e-mail e deixe o CPF só com dígitos antes de gravar.
- O e-mail é único **ignorando maiúsculas** (`Ana@x.com` = `ana@x.com`).

| Situação | Erro do banco | Resposta sugerida |
|---|---|---|
| E-mail já existe | `23505`, `uq_usuario_email` | 409 "E-mail já cadastrado" |
| CPF já existe | `23505`, `uq_usuario_cpf` | 409 "CPF já cadastrado" |
| CPF ou e-mail em formato inválido | `23514`, `ck_usuario_cpf` / `ck_usuario_email` | 400/422 |

**Login (UC03)**

```sql
SELECT id_usuario, nome, senha_hash, perfil
FROM usuario
WHERE lower(email) = lower(:email) AND ativo = TRUE;
```

Use `lower(email) = lower(:email)`: o índice único é sobre `lower(email)`, e com `WHERE email = :email` quem digitar com outra caixa não seria encontrado. Se o usuário não existir **ou** a senha não bater, devolva a **mesma mensagem genérica** ("credenciais inválidas"). Se bater, emita o token e devolva o `perfil` para a tela escolher o painel.

**Token (RNF08).** Os três serviços validam o **mesmo** token. Sugestão de conteúdo: `sub` = `id_usuario`, `perfil` e `exp`. A chave fica em **variável de ambiente**, nunca no código ou no GitHub (decisão nº 2).

**Administrador inicial (a única pendência que bloqueia o primeiro login).** No `01_autenticacao.sql`, seção 3, o `INSERT` do administrador está comentado, aguardando um hash. Gere o hash de uma **senha temporária de desenvolvimento** (nunca uma senha pessoal) e passe para o José Neres:

```python
import bcrypt
print(bcrypt.hashpw(b"SenhaTemporariaDeDesenvolvimento", bcrypt.gensalt()).decode())
```

**Desativar usuário:** nunca `DELETE`; use `UPDATE usuario SET ativo = FALSE WHERE id_usuario = :id;`.

**API de usuários (Could have).** É sua, conforme o planejamento e o UML (que atribui "gestão de usuários" à Autenticação). A tela do administrador chama **a sua API** para isso. Exija token com `perfil = ADMINISTRADOR`, nunca devolva `senha_hash` e impeça que o único administrador se desative.

**Testes de integração:** cobrir cadastro duplicado (e-mail com caixa diferente e CPF), formatos inválidos, login com conta inativa e com senha errada, token de cliente em rota de administrador, e pedido criado com o `id_usuario` do token.

**Combinado com o José:** você passa o hash do administrador (semana 5) e recebe o usuário de aplicação e o endereço do banco na AWS (semana 5), por canal seguro.

### 6.2 Marcos — serviço Administrador (`loja_administrador`)

**Sua parte:** API de produtos, categorias e estoque por variação; atendimento de pedidos (atualizar status e cancelar com justificativa); notificações; relatório de vendas em PDF; documentação das rotas; publicação na Azure.

**O que você usa do banco:** é o único serviço que escreve em `categoria`, `produto`, `variacao`, `pedido`, `item_pedido`, `pagamento` e `notificacao`. O serviço Cliente do Tiago acessa tudo isso pela sua API.

**Regras de ouro**

1. **Estoque só muda com `UPDATE` condicional**, em transação, **checando as linhas afetadas**.
2. **O `id_usuario` do pedido vem do token**, nunca do corpo da requisição.
3. **`preco_unitario` é copiado do produto** na hora da compra, não digitado.
4. **Remover produto = `ativo = FALSE`.** Não use `DELETE` em `produto` ou `variacao` quando houver pedidos.
5. **A mudança de status é validada pelo banco.** Você não precisa atualizar `data_atualizacao` nem checar a ordem do fluxo, mas **precisa tratar** o erro `23514` / `ck_pedido_transicao_status` (resposta 409 ou 422).
6. **Só cancele pedido `ABERTO` ou `SEPARADO`** (filtro no `WHERE`).
7. **Calcule `valor_total`** a partir dos itens, na mesma transação do pedido.

**Onde cada funcionalidade mexe**

| Funcionalidade | Tabelas |
|---|---|
| Catálogo | `produto`, `variacao`, `categoria` (filtrar `produto.ativo = TRUE`) |
| Gerenciar produtos e categorias (UC04) | `produto`, `categoria` |
| Controlar estoque (RF12) | `variacao` |
| Realizar pedido (UC01) | `pedido`, `item_pedido`, `pagamento`, `variacao`, `notificacao` |
| Atender e cancelar pedido (UC02) | `pedido`, `variacao`, `pagamento`, `notificacao` |
| Acompanhar pedido e notificações | `pedido` e `notificacao`, por `id_usuario` |
| Relatório de vendas em PDF | `pedido`, `item_pedido`, `variacao`, `produto` |

**Catálogo (exemplo).** Para o filtro do Tiago, acrescente `AND v.tamanho = :tamanho AND v.cor = :cor` e, se for o caso, `AND v.quantidade_estoque > 0`.

```sql
SELECT p.id_produto, p.nome, p.preco, c.nome AS categoria,
       v.id_variacao, v.tamanho, v.cor, v.quantidade_estoque
FROM produto p
JOIN categoria c ON c.id_categoria = p.id_categoria
JOIN variacao  v ON v.id_produto   = p.id_produto
WHERE p.ativo = TRUE
ORDER BY p.nome, v.tamanho, v.cor;
```

**Remover produto (UC04).** Verifique pedidos em andamento antes e, depois da confirmação do administrador, desative:

```sql
SELECT COUNT(*)
FROM item_pedido i
JOIN variacao v ON v.id_variacao = i.id_variacao
JOIN pedido  p ON p.id_pedido   = i.id_pedido
WHERE v.id_produto = :id_produto
  AND p.status IN ('ABERTO', 'SEPARADO', 'ENVIADO');

UPDATE produto SET ativo = FALSE WHERE id_produto = :id_produto;
```

**Criar pedido, atualizar status e cancelar:** o SQL completo está em `extras/consultas.sql` (consultas 5 e 6). Veja a seção 7.

**SQLAlchemy:** use apenas para **mapear** as tabelas existentes. Não use `create_all()` nem migrações: o esquema vem dos scripts SQL. Não envie `id`, `numero_pedido` nem `data_atualizacao` nos `INSERT`/`UPDATE`: o banco preenche.

**Combinado com o José:** o usuário de aplicação e o endereço do banco na Azure (semana 5); qualquer consulta, índice ou coluna nova que você precisar, peça **antes da semana 5** (seção 12).

### 6.3 Tiago — serviço Cliente

**Sua parte:** catálogo com filtros por tamanho e cor, fluxo de pedido, acompanhamento de status, consulta de notificações, tela do cliente responsiva e publicação no Google Cloud.

**O que você usa do banco:** **nada diretamente.** Todos os dados vêm da API do serviço Administrador. O que você precisa conhecer do banco são as **regras**, para a tela e as chamadas respeitarem o que o banco aceita:

- Exiba só produtos ativos e, de preferência, só variações com estoque.
- Ao criar um pedido, envie à API: itens (`id_variacao` e `quantidade`), forma de pagamento e endereço. **Não envie preço**: o Administrador o busca no banco.
- A criação devolve o `numero_pedido` (ex.: `PED-000001`) para mostrar ao cliente.
- Use os status e as formas de pagamento da seção 4 **exatamente como estão**.
- Se a API responder que um item está sem estoque, mostre a mensagem de indisponibilidade e peça outro tamanho ou cor (fluxo alternativo do UC01).
- Enquanto a API do Marcos não existir, trabalhe com os **dados de exemplo** da carga inicial (3 produtos, 10 variações).

### 6.4 Jonas — tela do administrador e contrato das APIs

**Sua parte:** painel do administrador (produtos, pedidos, relatórios e usuários), consolidação do contrato das APIs, UML e documentação final.

**O que você usa do banco:** **nada diretamente.** A tela consome a API do Marcos (produtos, pedidos, relatórios) e a API do Júlio (usuários).

- Use os **valores fixos da seção 4** nos seletores (status, forma de pagamento, perfil).
- **Ofereça "Cancelar" só para `ABERTO` ou `SEPARADO`**, e os botões de avançar status conforme o fluxo (por exemplo, `ABERTO` só avança para `SEPARADO`). O cancelamento exige o campo de justificativa.
- Ao fechar o contrato das APIs, confirme com o Marcos os campos de cada resposta (por exemplo, `numero_pedido` e itens com nome do produto, tamanho e cor, para a tela de atendimento não precisar de várias chamadas).
- O relatório de vendas considera "venda" todo pedido **não cancelado** (decisão nº 7: confirme se a equipe concorda).
- A classe `Relatorio` e a classe `Token` do diagrama de classes **não têm tabela** no banco (decisão nº 6): atualize o diagrama ou cite a justificativa da seção 2.4.

---

## 7. Fluxos principais, consultas e dados de teste

O SQL completo e executável dos fluxos está em **`extras/consultas.sql`**, que é a fonte única (evita cópias que se desencontram). Aqui ficam os princípios.

**Criar pedido (consulta 5, UC01).** Tudo em **uma transação**: (1) reservar o estoque de cada item com `UPDATE ... WHERE quantidade_estoque >= :qtd`; (2) criar o pedido (número, status `ABERTO` e datas vêm do banco); (3) gravar cada item copiando o preço atual do produto ativo; (4) calcular o `valor_total`; (5) registrar o pagamento; (6) notificar o cliente. **Verifique as linhas afetadas nos passos 1 e 3**: se for zero, não havia estoque (ou o produto está inativo) e é preciso dar `ROLLBACK`. Sem essa checagem, o pedido seria criado sem estoque reservado. O `UPDATE` condicional também resolve a concorrência: se dois clientes compram a última peça juntos, o banco atende um de cada vez e o segundo afeta 0 linhas.

**Atualizar status (UC02).** Basta `UPDATE pedido SET status = :novo`. O trigger valida o fluxo e atualiza `data_atualizacao`. Se a mudança for proibida, o banco devolve `23514` e **a notificação não deve ser criada**: faça tudo na mesma transação.

**Cancelar pedido (consulta 6, UC02).** Um **único comando** cancela o pedido, repõe o estoque, cancela o pagamento e avisa o cliente (`WITH` encadeado). Se o pedido não puder ser cancelado (inexistente, ou já `ENVIADO`, `ENTREGUE` ou `CANCELADO`), **nada muda** e o comando retorna zero linhas, o que impede repor estoque duas vezes. O serviço deve ler "0 linhas" como "não foi possível cancelar" e avisar o administrador.

### `extras/consultas.sql`

Execute **uma consulta por vez**. Valores com dois pontos (`:data_inicio`...) são parâmetros: o DBeaver pergunta cada um. No código do serviço use parâmetros do driver; **nunca** monte SQL concatenando texto.

| Nº | Consulta | Altera dados? |
|---|---|---|
| 1 | Estoque por variação, com alerta "SEM ESTOQUE" e "ESTOQUE BAIXO" (até 3 unidades) | Não |
| 2 | Pedidos por status: resumo e lista | Não |
| 3 | Vendas por período: totais e dia a dia | Não |
| 4 | Produtos mais vendidos | Não |
| 5 | Criar pedido com reserva de estoque | **Sim** (termina em `ROLLBACK`) |
| 6 | Cancelar pedido com reposição de estoque | **Sim** (termina em `ROLLBACK`) |

- **"Venda"** = pedido **não cancelado** (decisão nº 7). O período `:data_inicio` e `:data_fim` é **inclusivo**, no formato `AAAA-MM-DD`.
- As consultas 5 e 6 terminam em `ROLLBACK` de propósito, para ver o passo a passo sem mexer nos dados. No serviço real, troque por `COMMIT`.

### `extras/administrador_dados_teste.sql`

**Somente desenvolvimento** (nunca no banco real da Azure). Cria 4 pedidos do cliente fictício `id_usuario = 9001`, em situações diferentes, para você ter o que consultar, atender e cancelar:

| Pedido | Status | Conteúdo | Valor |
|---|---|---|---|
| `PED-000001` | `ABERTO` | 2x Camiseta Básica M Branco + 1x Calça Jeans 40 Azul | 239,70 |
| `PED-000002` | `SEPARADO` | 1x Camiseta Básica G Branco | 49,90 |
| `PED-000003` | `ENTREGUE` (há 10 dias) | 1x Vestido Midi Floral P | 159,90 |
| `PED-000004` | `CANCELADO` (com justificativa) | 1x Camiseta Básica G Preto | 49,90 |

Os pedidos não cancelados já baixaram o estoque (5 peças, de 75 para 70), como o serviço fará na prática. O arquivo recusa rodar duas vezes e traz uma **seção de limpeza** (devolve o estoque e apaga os pedidos do cliente 9001) e uma **seção de testes das regras** (nove comandos que devem dar erro). Dica: ao criar pedidos manuais para testar, use `id_usuario = 9001`, para a limpeza também removê-los.

---

## 8. O que o banco garante e o que fica por conta do código

**O banco garante:**

- Estoque nunca negativo; preços e valores nunca negativos; quantidade do item sempre maior que zero.
- E-mail e categoria sem repetição (ignorando maiúsculas); CPF e número do pedido sem repetição.
- Formato mínimo de e-mail e CPF com 11 dígitos.
- Nome, tamanho, cor, endereço e mensagem nunca vazios.
- Mesma combinação produto + tamanho + cor não repetida; mesma variação não repetida no mesmo pedido; um pagamento por pedido.
- Status, perfil, forma e situação de pagamento só com valores válidos.
- **Fluxo de status respeitado** e **`data_atualizacao` atualizada sozinha** (trigger).
- Pedido cancelado sempre com justificativa.
- Itens, pagamentos e variações só apontam para o que existe (dentro do mesmo banco).

**Fica por conta do código:**

- Calcular `pedido.valor_total` a partir dos itens.
- Reservar e repor estoque na transação certa, **checando quantas linhas o `UPDATE` afetou**.
- Exigir pelo menos um item por pedido.
- Verificar se o `id_usuario` existe e está ativo na Autenticação.
- Manter o pagamento coerente com o pedido.
- Limpar e normalizar e-mail (sem espaços) e CPF (só dígitos); nunca expor `senha_hash`.
- Traduzir os erros do banco em respostas amigáveis (seção 9).

**Sobre a numeração dos pedidos:** o número (`PED-000001`...) vem de uma sequência do banco que **nunca volta atrás**, nem em `ROLLBACK`, nem em tentativa que deu erro. Por isso a numeração pode ter "buracos" (por exemplo, de `PED-000010` para `PED-000012`). É normal, e garante que um número nunca se repete.

---

## 9. Erros do banco

Quando o banco recusa uma operação, o driver devolve o **SQLSTATE** e o **nome da restrição**:

| Código | Significado | Resposta sugerida |
|---|---|---|
| `23505` | Valor duplicado (UNIQUE) | 409 Conflito |
| `23514` | Violou uma regra (CHECK ou trigger) | 400, 409 ou 422 |
| `23503` | Chave estrangeira | 400 ou 404 |
| `23502` | Campo obrigatório vazio | 400 |

```python
except psycopg2.Error as e:
    codigo = e.pgcode                    # ex.: '23514'
    restricao = e.diag.constraint_name   # ex.: 'ck_pedido_transicao_status'
```

No `psycopg` 3, use `e.sqlstate` e `e.diag.constraint_name`. O **catálogo completo** (cada restrição, o que significa e uma mensagem sugerida) está na **seção 7 do `dicionario_de_dados.md`**. Os mais importantes para as APIs:

| Restrição | Quando acontece | Quem trata |
|---|---|---|
| `ck_pedido_transicao_status` | Mudança de status fora do fluxo | Marcos (resposta 409/422) e Jonas (a tela não deve oferecer a opção) |
| `ck_pedido_justificativa` | Cancelar sem justificativa | Marcos e Jonas |
| `ck_variacao_estoque` | Estoque ficaria negativo | Marcos |
| `uq_usuario_email` | E-mail repetido, mesmo com caixa diferente | Júlio |
| `ck_usuario_cpf`, `ck_usuario_email` | Formato inválido | Júlio |

---

## 10. Segurança

As regras (senhas, credenciais, usuário de banco por serviço, consultas parametrizadas e dados de teste) estão no **README, seção 8**.

---

## 11. Próximas etapas e cronograma do banco

Conforme o Planejamento Inicial, o que o José entrega e quando:

| Semana | O que o José entrega | O que depende de outros |
|---|---|---|
| 4 | Modelo do banco e scripts de criação | *(concluído)* |
| 4 | Dicionário de dados e diagramas | *(concluído)* |
| 5 | Revisão do esquema com a equipe | **Todos** revisam este guia e o dicionário e levantam ajustes |
| 5 | Bancos criados na **AWS** e na **Azure**, carga inicial, índices e usuários de aplicação | **Júlio** entrega o hash do administrador; **Júlio e Marcos** recebem as credenciais por canal seguro |
| 6 | Consultas de pedidos por status e vendas por período | *(prontas em `extras/consultas.sql`)* |
| 6 | Rotina de backup e restauração | |
| 7 | Dicionário final, verificação do backup e do desempenho das consultas | **Júlio** e **Marcos** avisam sobre consultas lentas |
| Contínuo | Apoio à conexão dos serviços com o banco | Peça ajuda na reunião semanal ou no grupo |

**Backup.** O caminho básico, que será praticado localmente antes da nuvem:

```bash
pg_dump -U postgres -F c -f loja_administrador.backup loja_administrador
pg_restore -U postgres -d loja_administrador loja_administrador.backup
```

O mesmo vale para `loja_autenticacao`. Para verificar, restaura-se em um banco vazio e confere-se se as contagens batem.

**Docker.** Será preparado um `docker-compose.yml` que sobe os dois bancos com os scripts, para cada integrante ter o ambiente com um comando (também é o "ambiente local de reserva" da análise de riscos). O PostgreSQL no Docker executa os `.sql` da pasta de inicialização em ordem alfabética, mas **sempre no banco padrão**, então os scripts `01` e `02` receberão um `\connect` no início (ou um script em shell).

**Nuvem.** Antes de criar qualquer coisa, serão conferidos créditos e limites gratuitos da AWS e da Azure. Cada banco recebe os scripts e um **usuário de aplicação** próprio. O ajuste de fuso do `00_criar_bancos.sql` precisa ser **repetido** nos bancos da nuvem (`ALTER DATABASE ... SET timezone TO 'America/Fortaleza'`), pois o `00` não roda lá.

---

## 12. Como pedir mudanças no banco

O procedimento (avisar, o José alterar primeiro o `.sql`, atualizar o dicionário e abrir o cartão "Mudança") está no **README, seção 7**.

---

## 13. Decisões da equipe

### Resolvidas

| Decisão | Resolução |
|---|---|
| Onde fica a API de usuários | **Serviço de Autenticação (Júlio)**, conforme o UML atual e o planejamento. |
| E-mail único ignorando maiúsculas | **Implementado** (`uq_usuario_email` sobre `lower(email)`). |
| Fuso horário | **Implementado** no `00_criar_bancos.sql` (`America/Fortaleza`); repetir na nuvem. |

### Pendentes

| Nº | Decisão | Proposta | Quem decide |
|---|---|---|---|
| 1 | Aprovar o modelo (tabelas e colunas) | Manter como está; ajustes antes da semana 5 | Todos |
| 2 | Como os serviços validam o token (chave secreta compartilhada ou chave pública) e onde a chave fica | Uma única abordagem, com a chave em variável de ambiente | Júlio, Marcos e Tiago |
| 3 | Nome do cliente nas telas de pedido (o usuário está em outro banco) | Consultar a API de Autenticação, ou guardar um `nome_cliente` copiado no pedido | Júlio e Marcos |
| 4 | **Cancelamento só em `ABERTO` e `SEPARADO`** (já aplicado pelo trigger) | Confirmar; liberar também `ENVIADO` custa uma linha no trigger | Marcos e Jonas |
| 5 | Formas de pagamento | PIX, cartão de crédito, cartão de débito, boleto e dinheiro (já implementadas) | Todos |
| 6 | `Relatorio` e `Token` do UML sem tabela | Manter sem tabela; atualizar o diagrama de classes ou citar a justificativa | Jonas |
| 7 | O que conta como "venda" no relatório | Pedidos **não cancelados** (implementado). Alternativa: só `ENTREGUE` | Jonas e Marcos |
| 8 | Limite de "estoque baixo" na consulta 1 | 3 unidades (sugestão) | Todos |

---

## Apêndice — Glossário

| Termo | Neste projeto |
|---|---|
| **Transação** | Grupo de comandos "tudo ou nada" (criar pedido, baixar estoque e registrar pagamento juntos). Começa com `BEGIN`. |
| **COMMIT / ROLLBACK** | `COMMIT` confirma a transação; `ROLLBACK` desfaz tudo o que ela fez. |
| **Chave primária / estrangeira** | PK identifica a linha (`id_pedido`); FK aponta para a PK de outra tabela e impede apontar para o que não existe. Não funciona entre bancos. |
| **Identity** | Coluna cujo número o banco gera (`GENERATED ALWAYS AS IDENTITY`). O código nunca informa. |
| **UNIQUE / CHECK** | Valor que não pode repetir (e-mail) / regra de validação da linha (`quantidade_estoque >= 0`). |
| **Índice** | "Índice remissivo" da tabela: acelera buscas. UNIQUE e PK criam índice sozinhos. |
| **Índice funcional** | Índice sobre uma expressão, como `lower(email)`; a consulta precisa usar a mesma expressão para aproveitá-lo. |
| **Sequência** | Contador do banco (`seq_numero_pedido`). Não volta atrás em `ROLLBACK`, por isso pode haver "buracos". |
| **Trigger** | Função que o banco executa sozinho quando algo acontece (aqui, ao mudar o status do pedido). |
| **CTE (`WITH`)** | Consulta nomeada dentro de um comando; no cancelamento, encadeia vários `UPDATE` para ocorrerem juntos. |
| **`RETURNING`** | Faz `INSERT`/`UPDATE` devolver as linhas afetadas (ex.: o `numero_pedido` recém-gerado). |
| **Exclusão lógica** | Marcar `ativo = FALSE` em vez de apagar, para preservar o histórico. |
| **SQLSTATE** | Código padrão de erro do SQL (`23505`, `23514`...), usado pela API para decidir a resposta. |
| **Parâmetro (`:nome`)** | Valor passado separado do texto do SQL, o que evita injeção de SQL. |
