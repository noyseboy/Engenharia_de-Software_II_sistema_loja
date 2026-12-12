# Banco de Dados — Sistema de Gestão e Vendas para Loja de Roupas

Scripts SQL e documentação do banco de dados (**PostgreSQL**) do projeto da disciplina de Engenharia de Software II, IFPI Campus Picos.

**Responsável pelo banco:** José Neres · **Versão:** 1.0 · **PostgreSQL:** 11 ou superior (desenvolvido na 18.3)

## Índice

1. [Comece por aqui](#1-comece-por-aqui)
2. [O que há neste repositório](#2-o-que-há-neste-repositório)
3. [Como montar o banco](#3-como-montar-o-banco)
4. [Os dois bancos em resumo](#4-os-dois-bancos-em-resumo)
5. [Regras que você precisa conhecer](#5-regras-que-você-precisa-conhecer)
6. [Convenções](#6-convenções)
7. [Como pedir mudanças](#7-como-pedir-mudanças)
8. [Segurança](#8-segurança)
9. [Perguntas rápidas](#9-perguntas-rápidas)

---

## 1. Comece por aqui

| Eu sou... | Leio primeiro | Preciso montar o banco? |
|---|---|---|
| **Júlio** (Autenticação) | Seção 6.1 de [`docs/documentacao_banco_de_dados.md`](docs/documentacao_banco_de_dados.md) | Sim: `loja_autenticacao` (scripts `00` e `01`) |
| **Marcos** (Administrador) | Seção 6.2 da documentação e [`extras/consultas.sql`](extras/consultas.sql) | Sim: `loja_administrador` (scripts `00` e `02`) |
| **Tiago** (Cliente) | Seção 6.3 e a seção 4 da documentação (valores fixos) | Não: usa a API do Marcos |
| **Jonas** (tela do administrador) | Seção 6.4 e a seção 4 da documentação | Opcional, para ver os dados de exemplo |
| **Quem quer consultar uma tabela, coluna ou erro** | [`docs/dicionario_de_dados.md`](docs/dicionario_de_dados.md) | Não |

Se você só tem 2 minutos: leia as seções 4 e 5 deste README.

---

## 2. O que há neste repositório

```
banco/
├── README.md
├── .gitignore
├── 00_criar_bancos.sql
├── 01_autenticacao.sql
├── 02_administrador.sql
├── extras/
│   ├── administrador_dados_teste.sql
│   └── consultas.sql
└── docs/
    ├── documentacao_banco_de_dados.md
    ├── dicionario_de_dados.md
    ├── diagrama_bd_autenticacao.png
    └── diagrama_bd_administrador.png
```

### Scripts de criação (raiz)

Executados **uma vez cada**, **nesta ordem**, cada um conectado no banco indicado.

| Arquivo | Conectado em | O que cria | Observações |
|---|---|---|---|
| [`00_criar_bancos.sql`](00_criar_bancos.sql) | `postgres` | Os bancos `loja_autenticacao` e `loja_administrador` e o fuso `America/Fortaleza` em ambos | Na nuvem este script **não** roda; veja a documentação, seção 11 |
| [`01_autenticacao.sql`](01_autenticacao.sql) | `loja_autenticacao` | Tabela `usuario`, índice único de e-mail (ignora maiúsculas) e comentários | O `INSERT` do administrador inicial está **comentado**, aguardando o hash do Júlio |
| [`02_administrador.sql`](02_administrador.sql) | `loja_administrador` | As 7 tabelas (`categoria`, `produto`, `variacao`, `pedido`, `item_pedido`, `pagamento`, `notificacao`), a sequência do número do pedido, o trigger do fluxo de status, os índices e a **carga inicial** (4 categorias, 3 produtos, 10 variações) | Rodar somente em banco vazio |

### Configuração do Git

| Arquivo | O que faz |
|---|---|
| [`.gitignore`](.gitignore) | Impede que subam ao repositório segredos (`.env`, chaves), backups e dumps (`*.backup`, `*.dump`), arquivos pessoais e arquivos de ferramentas. Os scripts `.sql` e a documentação **sobem normalmente**. Rascunhos de SQL só seus podem se chamar `*.local.sql` ou `rascunho*.sql`. |

### Extras (`extras/`)

Arquivos de apoio. **Não** fazem parte da criação do banco.

| Arquivo | O que é | Quem usa | Cuidado |
|---|---|---|---|
| [`extras/consultas.sql`](extras/consultas.sql) | 6 consultas: estoque por variação, pedidos por status, vendas por período, produtos mais vendidos, **criar pedido** com reserva de estoque e **cancelar pedido** com reposição | Marcos (base para as rotas e o relatório); José (validação) | Executar **uma por vez**. As consultas 5 e 6 alteram dados, mas terminam em `ROLLBACK` de propósito |
| [`extras/administrador_dados_teste.sql`](extras/administrador_dados_teste.sql) | 4 pedidos fictícios do cliente `id_usuario = 9001` (aberto, separado, entregue e cancelado), com seção de limpeza e 9 testes de regras que devem dar erro | Quem desenvolve telas e APIs, para ter pedidos para consultar e cancelar | **Só em desenvolvimento.** Nunca no banco real da nuvem |

### Documentação (`docs/`)

| Arquivo | O que contém |
|---|---|
| [`docs/documentacao_banco_de_dados.md`](docs/documentacao_banco_de_dados.md) | **Guia da equipe:** como o banco foi construído, o que há nele, quem usa o quê, guia de cada integrante, fluxos, erros, segurança, cronograma do banco, como pedir mudanças e decisões pendentes |
| [`docs/dicionario_de_dados.md`](docs/dicionario_de_dados.md) | **Referência técnica:** cada tabela, coluna, tipo, restrição e índice; a sequência e o trigger; a matriz de status; o catálogo de erros com mensagens sugeridas |
| [`docs/diagrama_bd_autenticacao.png`](docs/diagrama_bd_autenticacao.png) | Diagrama do banco de autenticação (exportado do DBeaver) |
| [`docs/diagrama_bd_administrador.png`](docs/diagrama_bd_administrador.png) | Diagrama do banco administrador (exportado do DBeaver) |

---

## 3. Como montar o banco

**Pré-requisitos:** PostgreSQL 11 ou superior (o projeto foi desenvolvido na 18.3; porta 5432) e DBeaver (ou outro cliente SQL). Abra e salve os arquivos em **UTF-8**.

1. Conectado em **`postgres`**: execute `00_criar_bancos.sql`.
2. Conectado em **`loja_autenticacao`**: execute `01_autenticacao.sql`.
3. Conectado em **`loja_administrador`**: execute `02_administrador.sql`.
4. *(Opcional, só em desenvolvimento)* Em `loja_administrador`: execute `extras/administrador_dados_teste.sql`.

No DBeaver, **Alt+X** executa o script inteiro. Confira sempre o banco ativo na barra superior (`public@loja_administrador`, por exemplo) antes de executar.

**Conferência rápida.** Depois do passo 3, em `loja_administrador`:

```sql
SELECT (SELECT COUNT(*) FROM categoria) AS categorias,
       (SELECT COUNT(*) FROM produto)   AS produtos,
       (SELECT COUNT(*) FROM variacao)  AS variacoes;
```

O resultado deve ser **4 | 3 | 10**.

**Recriar do zero** (apaga tudo; feche antes as conexões abertas nos dois bancos). Em `postgres`:

```sql
DROP DATABASE loja_administrador;
DROP DATABASE loja_autenticacao;
```

e repita os passos 1 a 3.

> Se o script der erro no meio, execute `ROLLBACK;`, corrija e rode de novo. Os scripts `01` e `02` rodam em transação: nada fica criado pela metade.

---

## 4. Os dois bancos em resumo

São dois bancos independentes, um por microsserviço. O serviço **Cliente não tem banco**: consome a API do Administrador.

| Banco | Serviço dono | Nuvem prevista | Tabelas |
|---|---|---|---|
| `loja_autenticacao` | Autenticação (Júlio) | AWS | `usuario` |
| `loja_administrador` | Administrador (Marcos) | Azure | `categoria`, `produto`, `variacao`, `pedido`, `item_pedido`, `pagamento`, `notificacao` |

| Tabela | O que guarda |
|---|---|
| `usuario` | Clientes e administradores (coluna `perfil`) |
| `categoria` | Categorias do catálogo |
| `produto` | Item do catálogo (nome, preço, marca), sem tamanho nem cor |
| `variacao` | Produto + tamanho + cor, com a **quantidade em estoque** |
| `pedido` | Cabeçalho do pedido (número `PED-000001`, cliente, status, valor, endereço) |
| `item_pedido` | O que foi comprado, com o **preço da época** |
| `pagamento` | Forma, valor e situação (apenas registro, sem operadora) |
| `notificacao` | Avisos ao cliente sobre mudanças de status |

**Atenção:** `pedido.id_usuario` e `notificacao.id_usuario` apontam para `usuario.id_usuario` de **outro banco**, **sem chave estrangeira**. O `id_usuario` deve vir sempre do **token já validado**.

---

## 5. Regras que você precisa conhecer

**Valores aceitos** (qualquer outro é recusado pelo banco):

| Campo | Valores |
|---|---|
| `usuario.perfil` | `CLIENTE`, `ADMINISTRADOR` |
| `pedido.status` | `ABERTO`, `SEPARADO`, `ENVIADO`, `ENTREGUE`, `CANCELADO` |
| `pagamento.forma` | `PIX`, `CARTAO_CREDITO`, `CARTAO_DEBITO`, `BOLETO`, `DINHEIRO` |
| `pagamento.situacao` | `PENDENTE`, `PAGO`, `CANCELADO` |

**Fluxo de status do pedido** (o banco recusa qualquer outra mudança):

```
ABERTO ──► SEPARADO ──► ENVIADO ──► ENTREGUE
   │           │
   └───────────┴──► CANCELADO   (exige justificativa; só a partir de ABERTO ou SEPARADO)
```

**As regras mais importantes:**

- **Estoque nunca fica negativo.** Reserve com `UPDATE ... WHERE quantidade_estoque >= :qtd` e **confira quantas linhas foram afetadas**.
- **Nada se apaga:** usuário e produto são desativados (`ativo = FALSE`).
- **E-mail e nome de categoria** são únicos ignorando maiúsculas. No login, use `lower(email) = lower(:email)`.
- **O preço do item é copiado** do produto na hora da compra.
- **O banco atualiza `data_atualizacao` sozinho** quando o status muda.
- **O número do pedido** é gerado pelo banco e **pode ter "buracos"** (a sequência não volta atrás).
- **Fuso:** os bancos usam `America/Fortaleza`. Na nuvem, o ajuste precisa ser repetido.

---

## 6. Convenções

Nomes, tipos e prefixos de restrições e índices (`fk_`, `uq_`, `ck_`, `ix_`) estão no **dicionário de dados, seção 1**: [`docs/dicionario_de_dados.md`](docs/dicionario_de_dados.md).

---

## 7. Como pedir mudanças

1. Avise no grupo ou na reunião semanal o que precisa e por quê.
2. O José avalia o impacto, altera **primeiro o arquivo `.sql`** e atualiza o dicionário e a documentação.
3. A mudança entra no quadro do GitHub Projects como cartão "Mudança".

**Ninguém altera o banco "na mão"** (direto no DBeaver, na nuvem ou na máquina de outro colega) sem passar pelo script, senão os ambientes ficam diferentes. Peça cedo: mudanças depois da semana 5, com os bancos na nuvem e dados reais, custam mais.

---

## 8. Segurança

- Credenciais do banco e a chave do token ficam em **variáveis de ambiente** ou `.env` **fora do Git**. Nunca no repositório, em prints ou no grupo.
- Senhas só como **hash bcrypt**. Nunca suba o hash de uma senha real.
- Consultas **sempre parametrizadas**; nunca concatene texto em SQL.
- **Um usuário de banco por serviço**, só com leitura e escrita nas tabelas do seu banco (sem poder apagar o banco nem alterar a estrutura). O usuário administrador do PostgreSQL fica só com o José.
- Evite CPF, telefone e endereço em logs.
- `extras/administrador_dados_teste.sql` é só para desenvolvimento.

---

## 9. Perguntas rápidas

| Pergunta | Resposta |
|---|---|
| Onde guardo dados no serviço Cliente? | Não guarda. Use a API do Administrador. |
| Como cancelo um pedido? | Veja a consulta 6 de `extras/consultas.sql` (documentação, seção 7). Só `ABERTO` ou `SEPARADO`, com justificativa. |
| O banco de autenticação veio vazio. É erro? | Não. O administrador inicial entra quando o Júlio fornecer o hash da senha. |
| O número do pedido pulou. É erro? | Não. A sequência nunca volta atrás. |
| O `SHOW timezone;` mostra UTC. | Reconecte: o fuso só vale para conexões abertas depois do `00`. |
| Recebi o erro `23514` com `ck_pedido_transicao_status`. | Você tentou uma mudança de status fora do fluxo (seção 5). |
| Preciso de uma coluna ou consulta nova. | Veja a seção 7. |

Dúvidas sobre o banco: fale com o **José Neres**.
