# DRE em regime de caixa

Dois containers: **PostgreSQL** (`db`) e a **aplicação** (`app`: interface web + API + extrator DB2 → PostgreSQL).
Histórico de decisões e análises: [PROJETO_DRE_CAIXA.md](PROJETO_DRE_CAIXA.md).

## Subir

```bash
cp .env.example .env        # preencha DB2_USER/DB2_PASSWORD e PG_PASSWORD (use um usuário DB2 somente leitura)
docker compose up -d --build
docker compose logs -f app
```

Acesse `http://localhost:8080` (porta em `APP_PORT`).

## Administração (`/admin.html`)

Tela para gerir as bases e acompanhar as cargas. Exige o **token de administração** (`ETL_ADMIN_TOKEN` do `.env`), informado uma vez por aba.

- **Conexões:** cada conexão liga uma base **DB2** (host, porta, base, usuário, senha) a um **banco PostgreSQL próprio** na mesma instância
  (criado automaticamente com o schema da DRE). A conexão **ativa** define quais dados a aplicação lê e apresenta; trocar a ativa troca a base inteira.
  As senhas são gravadas cifradas (`APP_SECRET_KEY`) no banco de controle (`dre_admin`) e nunca voltam pela API.
  Excluir uma conexão remove só o cadastro: o banco PostgreSQL e os dados são mantidos.
- **Carga de dados:** situação, última carga, volume e cobertura por mês (dias com dados e dias com divergência de conciliação);
  **carga manual por período** com barra de progresso (janela atual, linhas, tempo decorrido e restante estimado) e botão de **cancelar**;
  histórico com o tempo de cada janela. Uma carga interrompida por queda/reinício é marcada como "Interrompida".
- Só há uma carga por vez em cada base; cargas em bases diferentes podem rodar ao mesmo tempo.

A primeira conexão é criada sozinha na primeira subida, a partir de `DB2_*` e `PG_DATABASE` do `.env`. Depois disso, as conexões são geridas só pela tela.

## Primeira carga (histórico)

A tela fica vazia até haver dados. O agendamento diário só reprocessa os últimos `ETL_JANELA_DIAS` dias, então rode uma vez o histórico:

```bash
docker compose exec app python -m dre.etl --backfill                 # de ETL_DATA_INICIAL até hoje
docker compose exec app python -m dre.etl --inicio 2026-01-01 --fim 2026-01-31   # período específico
```

Medições no DB2 de produção: ~3 a 6 s por dia. Estimativa do histórico completo (mai/2024 a hoje): cerca de 1 a 1,5 hora.
Cada janela é gravada de forma idempotente (apaga e reinsere o período), então pode ser reexecutada sem duplicar.

## Como funciona

- **Extração:** `app/sql/analitico.sql` é a consulta analítica oficial, rodada por janela de dias para todas as empresas da DRE.
  Os valores dos parâmetros `:RA_*` são injetados como literais tipados (`app/dre/db2.py`).
- **Configuração:** as tabelas `DRE_*` e o plano de contas são copiados integralmente a cada carga.
- **Cálculo:** `app/dre/calc.py` monta a árvore: linhas T somam/descontam grupos, linhas A somam os lançamentos do grupo,
  e as contas abrem em subcontas pela hierarquia do código do plano de contas.
- **Conciliação:** `GET /api/conciliacao` compara, por dia, o saldo da DRE com o saldo contábil das contas base
  (equivale à consulta sintética).

## Endpoints

| Método | Rota | Descrição |
|---|---|---|
| GET | `/api/dre?inicio&fim&empresas&visao` | Árvore da DRE (`visao`: mensal, diaria, total) |
| GET | `/api/lancamentos?...&grupo&conta&periodo` | Lançamentos de um nó (conta inclui subcontas; `grupo=nc` = não classificados) |
| GET | `/api/conciliacao?inicio&fim` | Diferença diária DRE x saldo contábil |
| GET | `/api/bases` | Bases cadastradas (id, nome, ativa) |
| GET | `/api/etl/status?conexao_id` | Situação, progresso e últimas cargas da base |
| GET | `/api/etl/execucoes/{id}/janelas` | Tempo e linhas de cada janela da carga |
| GET | `/api/etl/cobertura` | Dias com dados e divergências por mês |
| POST | `/api/admin/carga` | Inicia carga por período (`inicio`, `fim`, `config`, `conexao_id`) |
| POST | `/api/admin/carga/cancelar` | Cancela a carga em andamento |
| GET/POST/PUT/DELETE | `/api/admin/conexoes[/{id}]` | Cadastro de conexões |
| POST | `/api/admin/conexoes/{id}/ativar` | Define a base ativa |
| POST | `/api/admin/conexoes/testar` | Testa DB2 e PostgreSQL |
| GET | `/api/health` | Saúde |

As rotas `/api/admin/*` exigem o header `X-Admin-Token`.

## Pontos de atenção

- **Sem autenticação de usuário** na leitura da DRE. Publique apenas em rede interna ou atrás de um proxy com login (decisão pendente). A administração tem token.
- **`APP_SECRET_KEY`** cifra as senhas das conexões. Guarde-a: se for trocada, as senhas cadastradas deixam de abrir (será preciso informá-las de novo).
- O cadastro e a base ativa ficam em memória/banco de um único processo; não rode mais de uma réplica da aplicação.
- **`ETL_RODAR_SP_FILA`** vem desligado. A `SP_PROCESSAFILADRE` *grava* no DB2; ligue só se a procedure não for executada por outro processo.
- O banco PostgreSQL não publica porta no host. Veja o comentário no `docker-compose.yml` para expor localmente.
- Backup: o dado vive no volume `pgdata`; como a fato é recriável a partir do DB2, o risco principal é a configuração, que também vem do DB2.
- O container usa `DB2CODEPAGE=1208` (UTF-8) para que acentos cheguem corretos.

## Estrutura

```
docker-compose.yml  Dockerfile  .env.example
app/
  requirements.txt
  sql/    analitico.sql  schema.sql
  dre/    main.py (API)  etl.py  db2.py  pg.py  calc.py  config.py  config_queries.py
  static/ index.html  app.js  style.css
```
