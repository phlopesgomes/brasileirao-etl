-- =====================================================================
-- Views analíticas (camada de consumo para o Power BI)
-- Executar DEPOIS da carga dos dados.
-- =====================================================================
USE brasileirao;

-- ---------------------------------------------------------------------
-- vw_partida_clube: "despivota" a partida → 2 linhas (uma por clube).
-- É a base para classificação, aproveitamento, desempenho casa/fora etc.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_partida_clube AS
SELECT
    p.id_partida, p.ano_temporada, p.rodada, p.data_partida,
    p.id_clube_mandante  AS id_clube,
    p.id_clube_visitante AS id_adversario,
    'Mandante'           AS mando,
    p.gols_mandante      AS gols_pro,
    p.gols_visitante     AS gols_contra,
    CASE p.resultado WHEN 'M' THEN 'V' WHEN 'E' THEN 'E' ELSE 'D' END AS resultado,
    CASE p.resultado WHEN 'M' THEN 3   WHEN 'E' THEN 1   ELSE 0   END AS pontos
FROM fato_partida p
UNION ALL
SELECT
    p.id_partida, p.ano_temporada, p.rodada, p.data_partida,
    p.id_clube_visitante, p.id_clube_mandante, 'Visitante',
    p.gols_visitante, p.gols_mandante,
    CASE p.resultado WHEN 'V' THEN 'V' WHEN 'E' THEN 'E' ELSE 'D' END,
    CASE p.resultado WHEN 'V' THEN 3   WHEN 'E' THEN 1   ELSE 0   END
FROM fato_partida p;

-- ---------------------------------------------------------------------
-- vw_classificacao: tabela final de cada temporada (critérios CBF:
-- pontos > vitórias > saldo > gols pró), já com a zona de cada clube.
-- Zona, por ordem de prioridade:
--   1. Libertadores / Sul-Americana -> ref_vaga_continental (pesquisa)
--   2. Rebaixamento -> calculado: os 4 últimos (2 em 2003)
-- Ex.: Palmeiras 2012 caiu, mas ganhou a Copa do Brasil -> Libertadores.
-- Obs.: não considera punições do STJD (ex.: perda de pontos em 2013).
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_classificacao AS
SELECT
    p.*,
    COALESCE(
        r.zona,
        CASE WHEN p.posicao > p.qtd_clubes - (CASE WHEN p.ano_temporada = 2003 THEN 2 ELSE 4 END)
             THEN 'Rebaixamento' END
    ) AS zona
FROM (
SELECT
    t.*,
    ROW_NUMBER() OVER (
        PARTITION BY t.ano_temporada
        ORDER BY t.pontos DESC, t.vitorias DESC, t.saldo_gols DESC, t.gols_pro DESC
    ) AS posicao,
    COUNT(*) OVER (PARTITION BY t.ano_temporada) AS qtd_clubes,
    ROUND(100 * t.pontos / (3 * t.jogos), 1) AS aproveitamento_pct
FROM (
    SELECT
        pc.ano_temporada,
        pc.id_clube,
        c.nome_exibicao                         AS clube,
        COUNT(*)                                AS jogos,
        SUM(pc.pontos)                          AS pontos,
        SUM(pc.resultado = 'V')                 AS vitorias,
        SUM(pc.resultado = 'E')                 AS empates,
        SUM(pc.resultado = 'D')                 AS derrotas,
        SUM(pc.gols_pro)                        AS gols_pro,
        SUM(pc.gols_contra)                     AS gols_contra,
        SUM(pc.gols_pro) - SUM(pc.gols_contra)  AS saldo_gols
    FROM vw_partida_clube pc
    JOIN dim_clube c ON c.id_clube = pc.id_clube
    GROUP BY pc.ano_temporada, pc.id_clube, c.nome_exibicao
) t
) p
JOIN dim_clube c2               ON c2.id_clube = p.id_clube
LEFT JOIN ref_vaga_continental r ON r.ano_temporada = p.ano_temporada
                                AND r.clube = c2.nome_clube;

-- ---------------------------------------------------------------------
-- vw_campeoes: o campeão de cada temporada.
-- Temporada encerrada: o 1º colocado.
-- Temporada em andamento: só entra se o título já estiver
-- matematicamente garantido, ou seja, se nenhum outro clube consegue
-- alcançar o líder mesmo vencendo todos os jogos que faltam.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_campeoes AS
SELECT
    c.ano_temporada,
    c.id_clube,
    c.clube,
    c.pontos,
    c.vitorias,
    c.saldo_gols,
    c.jogos,
    CASE WHEN t.em_andamento = 1 THEN 'Campeão antecipado' ELSE 'Campeão' END AS situacao
FROM vw_classificacao c
JOIN dim_temporada t ON t.ano_temporada = c.ano_temporada
WHERE c.posicao = 1
  AND (
        t.em_andamento = 0
        OR c.pontos > (
            SELECT MAX(o.pontos + 3 * (2 * (o.qtd_clubes - 1) - o.jogos))
            FROM vw_classificacao o
            WHERE o.ano_temporada = c.ano_temporada
              AND o.posicao > 1
        )
      );

-- Conferência: clubes da tabela de referência que não existem em dim_clube
-- (nome escrito diferente). Esta consulta NÃO pode devolver linhas.
SELECT r.ano_temporada, r.clube
FROM ref_vaga_continental r
LEFT JOIN dim_clube c ON c.nome_clube = r.clube
WHERE c.id_clube IS NULL;
