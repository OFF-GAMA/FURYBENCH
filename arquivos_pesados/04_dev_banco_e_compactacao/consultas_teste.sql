-- ============================================================================
-- CONSULTAS DE TESTE DE DESEMPENHO - BANCO ERP EMPRESA (SQLite)
-- Arquivo alvo: banco_erp_empresa.sqlite
-- Dica: abra no DBeaver, DB Browser for SQLite, DataGrip ou CLI sqlite3
-- e ative o cronômetro para medir o tempo de resposta da máquina.
-- ============================================================================

-- 1. Agregação pesada com JOIN entre as 4 tabelas (2M de itens x 500k pedidos)
-- Estressa CPU, leitura em disco e memória para hash/sort de grupos.
SELECT
    c.uf,
    p.categoria,
    COUNT(DISTINCT pe.id) AS qtd_pedidos,
    SUM(ip.quantidade) AS total_itens,
    ROUND(SUM(ip.subtotal), 2) AS faturamento_total,
    ROUND(AVG(ip.subtotal), 2) AS media_item
FROM itens_pedido ip
INNER JOIN pedidos pe ON pe.id = ip.pedido_id
INNER JOIN clientes c ON c.id = pe.cliente_id
INNER JOIN produtos p ON p.id = ip.produto_id
WHERE pe.status IN ('Faturado', 'Entregue')
  AND pe.data_pedido >= '2024-01-01'
GROUP BY c.uf, p.categoria
ORDER BY faturamento_total DESC
LIMIT 30;

-- 2. Ranking dos Top 50 clientes por faturamento e volume de pedidos
SELECT
    c.id AS cliente_id,
    c.nome,
    c.uf,
    c.segmento,
    COUNT(pe.id) AS total_pedidos,
    ROUND(SUM(pe.valor_total), 2) AS valor_acumulado,
    ROUND(AVG(pe.valor_total), 2) AS ticket_medio
FROM pedidos pe
INNER JOIN clientes c ON c.id = pe.cliente_id
WHERE pe.status <> 'Cancelado'
GROUP BY c.id, c.nome, c.uf, c.segmento
ORDER BY valor_acumulado DESC
LIMIT 50;

-- 3. Varredura textual (Full Scan com LIKE) na tabela de 2 milhões de itens
-- Testa leitura sequencial e I/O do SSD/HDD ao varrer observações não indexadas.
SELECT
    COUNT(*) AS ocorrencias,
    ROUND(SUM(subtotal), 2) AS soma_filtrada
FROM itens_pedido
WHERE observacao LIKE '%URGENTE%'
   OR observacao LIKE '%REVISAO_FISCAL%';

-- 4. Evolução mensal de vendas por filial (agregação temporal)
SELECT
    SUBSTR(data_pedido, 1, 7) AS ano_mes,
    filial,
    COUNT(*) AS qtd_pedidos,
    ROUND(SUM(valor_total), 2) AS receita_bruta,
    ROUND(AVG(valor_total), 2) AS ticket_medio
FROM pedidos
WHERE status <> 'Cancelado'
GROUP BY ano_mes, filial
ORDER BY ano_mes DESC, receita_bruta DESC
LIMIT 120;
