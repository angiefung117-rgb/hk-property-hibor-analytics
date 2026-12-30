# Hong Kong Property Market & HIBOR Transmission Analytics (2015–2026)

## Executive Summary

An end-to-end data analytics pipeline examining how 1-month HIBOR and Prime-capped H-plan mortgage rates transmit into Hong Kong private domestic home prices, rental yields, and carry spreads across flat classes (Classes A–E).

- **Coverage:** 142 monthly observations (`2015-01` to `2026-10`; 852 class-month rows) combining HKMA Daily HIBOR Fixing API feeds with Rating and Valuation Department (RVD) Property Market Statistics.
- **Market Divergence:** Territory-wide home prices (`All Classes`) stood **19.87% below** their September 2021 peak (`398.1` to `319.0`) as of October 2026. Small flats (**Class A**, <40 m²) experienced the deepest correction (**-23.57%**), whereas mid-to-large segments (**Classes C–E**) declined **12.85%–14.59%**.
- **Carry Spread Inflection:** Driven by lower capital values and resilient rents, **Class A** gross rental yields reached **3.60%** in October 2026—the only flat class achieving **positive carry (+0.10 pp)** over the **3.50%** effective H-plan mortgage rate. Classes B–E remained in negative carry (**-0.40 pp** to **-1.10 pp**).
- **Econometric Validation:** Distributed-lag models on stationary monthly log returns show negative rate pass-through peaking at a **2-month lag** (`-0.59 pp`, *p* = 0.055 for 1M HIBOR; `-1.17 pp`, *p* = 0.088 for effective H-plan rates), with higher explanatory power for capped mortgage rates (Adj. *R²* = 0.034 vs. 0.007). Strong residual autocorrelation (Ljung-Box *p* < 0.001) confirmed the necessity of **Newey-West (HAC)** standard errors, and 3-month Granger causality tests were non-significant (*p* = 0.30 and *p* = 0.38), reflecting transaction stickiness, Prime-cap buffering, and 2024 stamp-duty policy shifts.

## Segment KPI Snapshot (as of 2026-10)


| Flat Class                   | Peak Index (Month) | Latest Index | Drawdown vs. Peak | Latest Yield | Eff. Mortgage Rate | Carry Spread |
| :--------------------------- | :----------------: | :----------: | :---------------: | :----------: | :----------------: | :----------: |
| **All Classes**              | 398.1 (`2021-09`) |    319.0    |      -19.87%      |      —      |       3.50%       |      —      |
| **Class A (<40 m²)**        | 443.8 (`2021-09`) |    339.2    |      -23.57%      |    3.60%    |       3.50%       |  **+0.10%**  |
| **Class B (40–69.9 m²)**   | 385.6 (`2021-07`) |    309.9    |      -19.63%      |    3.10%    |       3.50%       |    -0.40%    |
| **Class C (70–99.9 m²)**   | 351.8 (`2019-05`) |    306.6    |      -12.85%      |    2.80%    |       3.50%       |    -0.70%    |
| **Class D (100–159.9 m²)** | 342.8 (`2021-10`) |    292.8    |      -14.59%      |    2.60%    |       3.50%       |    -0.90%    |
| **Class E (≥160 m²)**      | 334.8 (`2018-07`) |    286.0    |      -14.58%      |    2.40%    |       3.50%       |    -1.10%    |

*Note: RVD publishes monthly market yields for Classes A–E only; `All Classes` yields are intentionally preserved as null via `LEFT JOIN`.*

## Key Visuals

### 1. Macro Regime: Home Prices vs. 1M HIBOR & Effective H-Plan Rate

![Macro Regime Overview](outputs/charts/01_macro_regime.png)

### 2. Class A Rental Carry Spread Tracker

![Class A Carry Spread](outputs/charts/02_carry_spread.png)

### 3. Distributed-Lag Rate Sensitivity (95% Newey-West CIs)

![Distributed-Lag Coefficients](outputs/charts/03_lag_coefficients.png)

### 4. Flat Class Cycle Comparison (Rebased Jan 2015 = 100)

![Flat Class Cycle Comparison](outputs/charts/04_class_sensitivity.png)

### 5. Interactive Excel Management Dashboard

![Excel Executive Summary](outputs/charts/05_excel_dashboard.png)

### 6. Power BI Dashboard — Page 1: Macro & Carry Monitor

![Power BI Macro & Carry Monitor](outputs/charts/06_powerbi_macro.png)

### 7. Power BI Dashboard — Page 2: Sensitivity & Econometrics

![Power BI Sensitivity & Econometrics](outputs/charts/07_powerbi_econometrics.png)

> **Power BI Deliverables:** [Download `.pbix` Dashboard](outputs/powerbi/HK_Property_HIBOR_Dashboard.pbix) | [View Static PDF Export](outputs/powerbi/HK_Property_HIBOR_Dashboard.pdf)

## Technical Architecture

1. **Python ETL (`scripts/01_fetch_hibor.py`, `scripts/02_clean_rvd.py`):** Paginated HKMA Open API extraction with holiday trading-day audits; automated cleaning of RVD multi-header `.xls` workbooks while preserving provisional data markers (`is_provisional`).
2. **SQLite & SQL (`scripts/03_build_db.py`, `sql/04_analytical_views.sql`):** Relational schema and master analytical view (`vw_property_hibor_master`) computing Prime-linked H-plan cap rates (`min(1M HIBOR + 1.30%, Cap)`), carry spreads, MoM/YoY returns, and multi-month rate lags via SQL window functions.
3. **R Econometrics & Visuals (`scripts/05_statistical_analysis.R`, `scripts/06_visualizations.R`):** ADF stationarity tests (levels vs. first differences), distributed-lag OLS with Newey-West HAC standard errors (`sandwich`/`lmtest`), Ljung-Box and Granger diagnostics, and 300-DPI `ggplot2` reporting charts.
4. **Excel Reporting (`outputs/excel/HK_Property_HIBOR_Report.xlsx`):** Three-tab executive workbook (`Executive_Summary`, `Monthly_Master`, `QA_&_Methodology`) featuring dynamic PivotCharts linked to a shared `flat_class` slicer and a complete QA/stationarity audit log.
5. **Power BI Interactive Dashboard (`outputs/powerbi/HK_Property_HIBOR_Dashboard.pbix`):** Two-page report (`Macro & Carry Monitor` and `Sensitivity & Econometrics`) built on a star schema (`Dim_Date` 1:N `Master_Data` plus standalone `Lag_Results`) with 7 DAX measures enabling dynamic date-range rebasing, regime slicing, conditional positive/negative carry formatting, and interactive R lag-model inspection.

## How to Reproduce

```bash
# 1. Install Python dependencies
pip install -r requirements.txt

# 2. Extract HKMA HIBOR, clean RVD .xls files, and build SQLite analytical view
python scripts/01_fetch_hibor.py
python scripts/02_clean_rvd.py
python scripts/03_build_db.py

# 3. Run R statistical validation and generate static charts
Rscript scripts/05_statistical_analysis.R
Rscript scripts/06_visualizations.R

# 4. Explore interactive dashboards
# - Excel: outputs/excel/HK_Property_HIBOR_Report.xlsx
# - Power BI: outputs/powerbi/HK_Property_HIBOR_Dashboard.pbix (or .pdf for static viewing)
```


```
