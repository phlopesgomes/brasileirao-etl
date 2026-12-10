# ⚽ Brasileirão Série A — Pipeline ETL (2003–2026)

![Python](https://img.shields.io/badge/Python-Pandas-3776AB?logo=python&logoColor=white)
![MySQL](https://img.shields.io/badge/MySQL-8.0-4479A1?logo=mysql&logoColor=white)
![Power BI](https://img.shields.io/badge/Power%20BI-Dashboard-F2C811?logo=powerbi&logoColor=black)
![Google Colab](https://img.shields.io/badge/Google-Colab-F9AB00?logo=googlecolab&logoColor=white)

Pipeline de dados de ponta a ponta sobre o Campeonato Brasileiro: ingestão de **duas fontes públicas**, limpeza e padronização com **Python/Pandas**, modelagem dimensional e carga em **MySQL**, com dashboard de duas páginas no **Power BI**.

São **9.545 partidas**, todas as temporadas da era dos pontos corridos, de 2003 a 2026.

![Visão geral](images/dashboard.png)

![Raio-X](images/raio_x.png)

## 🏗️ Arquitetura

```
GitHub (2003–2024) ──┐                                              ┌─► MySQL (esquema estrela + views) ─► Power BI
                     ├─► Pandas: perfil → limpeza → união → testes ─┤
football-data (2025+)┘          (camada silver)                     └─► output/*.csv (camada gold)
                                                                           ▲
                          referencia/ref_vaga_continental.csv ─────────────┘ (vagas pesquisadas)
```

| Etapa | O que acontece |
|---|---|
| **Extract** | Download das duas fontes, com cópia bruta imutável em `data/raw/` (camada bronze) |
| **Profiling** | Diagnóstico de nulos, duplicidades e inconsistências antes de qualquer limpeza |
| **Transform** | Schema padronizado, tipos, temporada, correção de datas, resultado recalculado, estádios e clubes unificados |
| **Union** | Junção das fontes com reconciliação nos anos em comum (2012–2024) |
| **Quality checks** | Testes automáticos com `assert`: o pipeline para se algo estiver errado (*fail fast*) |
| **Load** | Esquema estrela no MySQL com PK, FK, CHECK, índices e views analíticas |
| **Visualização** | Dashboard no Power BI com tema, fundos e layout próprios |

## 📁 Estrutura

```
├── notebooks/ETL_BRASILEIRAO.ipynb   # pipeline completo (Colab ou local)
├── sql/
│   ├── 01_schema.sql                 # banco, tabelas, PK/FK, CHECKs, índices
│   ├── 02_views.sql                  # vw_partida_clube, vw_classificacao, vw_campeoes
│   └── 03_load_csv.sql               # carga dos CSVs via MySQL Workbench
├── referencia/
│   └── ref_vaga_continental.csv      # vagas na Libertadores/Sul-Americana por temporada
├── powerbi/
│   ├── brasileirao_dashboard.pbix    # dashboard
│   ├── tema_brasileirao.json         # tema escuro customizado
│   ├── fundo_visao_geral.png         # plano de fundo da página 1
│   └── fundo_raio_x.png              # plano de fundo da página 2
└── images/                           # prints do dashboard
```

## 🔍 Problemas de qualidade encontrados e tratados

| # | Problema na fonte | Tratamento |
|---|---|---|
| 1 | Temporada 2020 terminou em fev/2021 (pandemia): ano civil ≠ temporada | Regra explícita de temporada + teste do nº de jogos esperado por temporada |
| 2 | **Datas erradas em 3 rodadas** (2008, 2009, 2010): data copiada de outra rodada, com clubes "jogando 2× no mesmo dia" | Detectado por teste de consistência; correção explícita e auditável |
| 3 | Coluna `vencedor` contradiz o placar (Brasiliense 0×1 Vasco, 2005) | Resultado sempre recalculado a partir dos gols |
| 4 | Estádios com espaços extras, marcação `*(PF)` e grafias múltiplas | `strip`, flag `portoes_fechados` e dicionário de-para (159 grafias → 96 estádios) |
| 5 | Nomes de clubes diferentes entre as fontes (`Flamengo RJ`, `Sport Recife`) | Normalização + de-para, com validação que interrompe o pipeline se surgir nome desconhecido |
| 6 | Fonte recente sem UF, estádio, rodada e técnicos | UF herdada do histórico; demais campos `NULL` documentados |
| 7 | Fonte recente com horário do Reino Unido e espaços extras em data/hora | Limpeza + conversão para horário de Brasília, **validada contra o histórico** |
| 8 | Nenhuma das fontes informa quem foi para a Libertadores ou a Sul-Americana | Tabela de referência pesquisada temporada a temporada, conferida com a classificação calculada |

**Reconciliação:** nos 4.939 jogos presentes nas duas fontes (2012–2024), **0 placares divergentes**.

**Validação:** os campeões calculados pela `vw_classificacao` batem com os campeões oficiais de 2003 a 2026, e o total de jogos (9.545) bate com o formato de cada temporada.

## 🗄️ Modelo de dados (esquema estrela)

| Tabela | Grão | Destaques |
|---|---|---|
| `fato_partida` | 1 linha por jogo | gols, resultado (M/E/V), rodada, estádio, técnicos, formações, portões fechados |
| `dim_clube` | clube | *role-playing dimension*: ligada 2× na fato (mandante e visitante) |
| `dim_estadio` | estádio | nomes unificados |
| `dim_temporada` | temporada | nº de clubes, rodadas, início/fim, temporada em andamento |
| `dim_estado` | UF | nome e região |
| `ref_vaga_continental` | clube × temporada | vaga conquistada (Libertadores ou Sul-Americana) e o motivo |
| `vw_partida_clube` | 1 linha por clube por jogo | base para métricas de desempenho |
| `vw_classificacao` | clube × temporada | pontos, V/E/D, saldo, posição (`ROW_NUMBER() OVER`), aproveitamento e **zona** |
| `vw_campeoes` | temporada | campeão de cada ano, incluindo **campeão antecipado** quando já não pode ser alcançado |

### Como a zona de cada clube é definida

A coluna `zona` da `vw_classificacao` é calculada no SQL, com esta prioridade:

1. **Libertadores** ou **Sul-Americana**, se o clube está na tabela de referência daquela temporada;
2. **Rebaixamento**, se terminou nas últimas posições (2 rebaixados em 2003, 4 nos demais anos);
3. vazio, nos outros casos.

A vaga continental tem prioridade porque um clube pode ganhar a vaga por outra competição mesmo terminando mal no Brasileiro. Exemplos: o **Palmeiras em 2012**, rebaixado mas campeão da Copa do Brasil, e o **Grêmio em 2026**, 16º colocado e na Libertadores 2027 pela Copa do Brasil.

### Campeão matematicamente garantido

A `vw_campeoes` mostra o campeão de temporadas encerradas e também o de temporadas em andamento, desde que o líder já não possa mais ser alcançado. A regra: os pontos do líder precisam ser maiores do que o máximo que qualquer outro clube ainda consegue somar (pontos atuais + 3 × jogos restantes).

## 📊 Dashboard

**Página 1: Visão geral**
- KPIs da temporada: partidas, gols, % de vitórias do mandante e média de gols por jogo
- Evolução da média de gols de 2003 a 2026 (independente do filtro de temporada)
- Classificação completa da temporada selecionada, colorida por zona (Libertadores, Sul-Americana e rebaixamento)

**Página 2: Raio-X da era dos pontos corridos**
- Títulos por clube e campeão de cada ano
- Quantas vezes cada clube terminou na zona escolhida (Libertadores, Sul-Americana ou rebaixamento)
- Filtro de período para comparar épocas

## ▶️ Como executar

**Opção A — local:** com o MySQL rodando:

```bash
pip install pandas sqlalchemy pymysql jupyter
```

```bash
cd notebooks && MYSQL_PASSWORD=suasenha jupyter notebook ETL_BRASILEIRAO.ipynb
```

O notebook cria o banco, carrega as tabelas e cria as views.

**Opção B — Google Colab + MySQL Workbench:** rode o notebook no Colab (ele baixa `brasileirao_gold.zip`), extraia os CSVs em `C:/brasileirao_etl/output/`, coloque o `ref_vaga_continental.csv` em `C:/brasileirao_etl/referencia/` e execute no Workbench: `01_schema.sql` → `03_load_csv.sql` → `02_views.sql`.

**Atualização:** basta repetir o processo. O schema é recriado (*full refresh*), então não há risco de duplicar partidas. Ao fim de cada temporada, ajuste `TEMPORADA_ATUAL` no notebook e acrescente as vagas continentais da temporada no `ref_vaga_continental.csv`.

## ⚠️ Limitações conhecidas

- A classificação é calculada pelos resultados em campo e não aplica punições do STJD (ex.: perda de pontos da Portuguesa em 2013, que mudou o rebaixamento daquele ano).
- As vagas continentais foram pesquisadas manualmente em fontes públicas; a tabela precisa ser atualizada a cada temporada.
- A fonte de 2025+ não informa rodada, estádio, técnicos e formações.
- Os títulos e classificações cobrem apenas a era dos pontos corridos (2003+).

## 🚀 Próximos passos

- [x] Zonas de Libertadores e Sul-Americana (tabela de referência pesquisada por temporada)
- [x] Página "Raio-X", com detecção automática de campeão matematicamente definido
- [ ] Layout para celular
- [ ] Automação da atualização semanal (script + Agendador de Tarefas)

## 📚 Fontes

- Histórico 2003–2024: [adaoduque/Brasileirao_Dataset](https://github.com/adaoduque/Brasileirao_Dataset)
- 2025 em diante: [football-data.co.uk](https://www.football-data.co.uk/brazil.php)
- Vagas continentais: pesquisa em fontes públicas (CBF, imprensa esportiva), conferida com a classificação calculada
