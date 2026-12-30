DROP VIEW IF EXISTS vw_property_hibor_master;

CREATE VIEW vw_property_hibor_master AS
WITH joined AS (
    SELECT
        p.year_month,
        p.flat_class,
        p.price_index,
        r.rental_index,
        y.market_yield,
        MAX(p.is_provisional, COALESCE(r.is_provisional, 0), COALESCE(y.is_provisional, 0)) AS is_provisional,
        h.hibor_1m_avg,
        h.hibor_1m_eom,
        h.hibor_1m_sd,
        h.hibor_3m_avg,
        h.trading_days,
        -- Approximate HK major-bank H-plan Prime-linked cap rate by regime
        CASE
            WHEN p.year_month < '2018-09' THEN 2.15
            WHEN p.year_month < '2019-11' THEN 2.38
            WHEN p.year_month < '2022-09' THEN 2.50
            WHEN p.year_month < '2023-09' THEN 3.625
            WHEN p.year_month < '2024-09' THEN 4.125
            WHEN p.year_month < '2025-01' THEN 3.625
            ELSE 3.50
        END AS h_plan_cap_rate
    FROM rvd_price_index p
    LEFT JOIN rvd_rental_index r
        ON p.year_month = r.year_month AND p.flat_class = r.flat_class
    LEFT JOIN rvd_yields y
        ON p.year_month = y.year_month AND p.flat_class = y.flat_class
    INNER JOIN hibor_monthly h
        ON p.year_month = h.year_month
),
with_rates AS (
    SELECT
        *,
        ROUND(
            CASE
                WHEN (hibor_1m_avg + 1.30) < h_plan_cap_rate THEN (hibor_1m_avg + 1.30)
                ELSE h_plan_cap_rate
            END, 4
        ) AS effective_mortgage_rate
    FROM joined
)
SELECT
    year_month,
    flat_class,
    price_index,
    rental_index,
    market_yield,
    is_provisional,
    hibor_1m_avg,
    hibor_1m_eom,
    hibor_1m_sd,
    hibor_3m_avg,
    h_plan_cap_rate,
    effective_mortgage_rate,
    ROUND(market_yield - effective_mortgage_rate, 4) AS carry_spread_eff,
    ROUND(market_yield - hibor_1m_avg, 4) AS carry_spread_raw,
    ROUND(
        (price_index - LAG(price_index, 1) OVER (PARTITION BY flat_class ORDER BY year_month))
        * 100.0 / LAG(price_index, 1) OVER (PARTITION BY flat_class ORDER BY year_month), 4
    ) AS price_mom_pct,
    ROUND(
        (price_index - LAG(price_index, 12) OVER (PARTITION BY flat_class ORDER BY year_month))
        * 100.0 / LAG(price_index, 12) OVER (PARTITION BY flat_class ORDER BY year_month), 4
    ) AS price_yoy_pct,
    ROUND(
        (rental_index - LAG(rental_index, 12) OVER (PARTITION BY flat_class ORDER BY year_month))
        * 100.0 / LAG(rental_index, 12) OVER (PARTITION BY flat_class ORDER BY year_month), 4
    ) AS rent_yoy_pct,
    LAG(hibor_1m_avg, 1) OVER (PARTITION BY flat_class ORDER BY year_month) AS hibor_1m_lag1,
    LAG(hibor_1m_avg, 2) OVER (PARTITION BY flat_class ORDER BY year_month) AS hibor_1m_lag2,
    LAG(hibor_1m_avg, 3) OVER (PARTITION BY flat_class ORDER BY year_month) AS hibor_1m_lag3,
    LAG(hibor_1m_avg, 6) OVER (PARTITION BY flat_class ORDER BY year_month) AS hibor_1m_lag6
FROM with_rates
ORDER BY flat_class, year_month;