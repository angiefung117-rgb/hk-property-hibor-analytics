suppressPackageStartupMessages({
  library(DBI)
  library(RSQLite)
  library(dplyr)
  library(tidyr)
  library(readr)
  library(tseries)
  library(lmtest)
  library(sandwich)
})

dir.create("outputs", recursive = TRUE, showWarnings = FALSE)

# 1. Connect to SQLite and load master analytical view
con <- dbConnect(SQLite(), "data/processed/hk_property.db")
master <- dbGetQuery(con, "SELECT * FROM vw_property_hibor_master") %>%
  mutate(date = as.Date(paste0(year_month, "-01"))) %>%
  arrange(flat_class, date)
dbDisconnect(con)

cat("=== Loaded vw_property_hibor_master ===\n")
cat("Rows:", nrow(master), "| Range:", min(master$year_month), "to", max(master$year_month), "\n\n")

# 2. Segment KPI Summary (for Chart 4 & Phase 4 Excel Executive Summary)
segment_kpis <- master %>%
  group_by(flat_class) %>%
  summarise(
    peak_index = max(price_index, na.rm = TRUE),
    peak_month = year_month[which.max(price_index)],
    latest_month = last(year_month),
    latest_index = last(price_index),
    drawdown_from_peak_pct = round((latest_index - peak_index) / peak_index * 100, 2),
    latest_rental_index = last(rental_index),
    latest_yield_pct = last(na.omit(market_yield)),
    latest_eff_mortgage_pct = last(effective_mortgage_rate),
    latest_carry_spread_pct = ifelse(
      all(is.na(carry_spread_eff)), NA_real_, last(na.omit(carry_spread_eff))
    ),
    .groups = "drop"
  )

write_csv(segment_kpis, "outputs/segment_summary_kpis.csv")
cat("=== Segment KPI Summary ===\n")
print(segment_kpis)
cat("\n")

# 3. Prepare All Classes time series for stationarity & lag tests
all_df <- master %>%
  filter(flat_class == "All Classes") %>%
  arrange(date) %>%
  mutate(
    d_log_price = (log(price_index) - dplyr::lag(log(price_index), 1)) * 100,
    d_hibor_1m  = hibor_1m_avg - dplyr::lag(hibor_1m_avg, 1),
    d_eff_rate  = effective_mortgage_rate - dplyr::lag(effective_mortgage_rate, 1)
  )

run_adf <- function(x, label) {
  x_clean <- na.omit(x)
  res <- suppressWarnings(adf.test(x_clean))
  tibble(
    series = label,
    n_obs = length(x_clean),
    adf_statistic = round(unname(res$statistic), 4),
    p_value = round(res$p.value, 4),
    stationary_at_5pct = ifelse(res$p.value < 0.05, "Yes", "No")
  )
}

adf_summary <- bind_rows(
  run_adf(all_df$price_index, "Raw Price Index (All Classes)"),
  run_adf(all_df$hibor_1m_avg, "Raw 1M HIBOR (%)"),
  run_adf(all_df$effective_mortgage_rate, "Raw Effective H-Plan Rate (%)"),
  run_adf(all_df$d_log_price, "Monthly Log Price Return (%)"),
  run_adf(all_df$d_hibor_1m, "First-Differenced 1M HIBOR (pp)"),
  run_adf(all_df$d_eff_rate, "First-Differenced Effective Rate (pp)")
)

write_csv(adf_summary, "outputs/adf_summary.csv")
cat("=== ADF Stationarity Tests ===\n")
print(adf_summary)
cat("\n")

# 4. Distributed-Lag Regressions (Lags 0-6) with Newey-West HAC Standard Errors
fit_lag_model <- function(df_sub, rate_col, model_label) {
  mod_df <- df_sub %>%
    arrange(date) %>%
    mutate(
      d_log_price = (log(price_index) - dplyr::lag(log(price_index), 1)) * 100,
      d_rate = .data[[rate_col]] - dplyr::lag(.data[[rate_col]], 1),
      lag0 = d_rate,
      lag1 = dplyr::lag(d_rate, 1),
      lag2 = dplyr::lag(d_rate, 2),
      lag3 = dplyr::lag(d_rate, 3),
      lag4 = dplyr::lag(d_rate, 4),
      lag5 = dplyr::lag(d_rate, 5),
      lag6 = dplyr::lag(d_rate, 6)
    ) %>%
    drop_na(d_log_price, lag0, lag1, lag2, lag3, lag4, lag5, lag6)

  fit <- lm(d_log_price ~ lag0 + lag1 + lag2 + lag3 + lag4 + lag5 + lag6, data = mod_df)
  nw_vcov <- NeweyWest(fit, prewhite = FALSE)
  ct <- coeftest(fit, vcov. = nw_vcov)
  lb <- Box.test(residuals(fit), lag = 12, type = "Ljung-Box")

  tibble(
    model = model_label,
    term = rownames(ct),
    estimate = round(ct[, 1], 4),
    std_error_nw = round(ct[, 2], 4),
    t_stat = round(ct[, 3], 3),
    p_value = round(ct[, 4], 4),
    conf_low = round(ct[, 1] - 1.96 * ct[, 2], 4),
    conf_high = round(ct[, 1] + 1.96 * ct[, 2], 4),
    significant_5pct = ifelse(ct[, 4] < 0.05, "Yes", "No"),
    r_squared = round(summary(fit)$r.squared, 4),
    adj_r_squared = round(summary(fit)$adj.r.squared, 4),
    ljung_box_p = round(lb$p.value, 4),
    n_obs = nrow(mod_df)
  )
}

lag_results <- bind_rows(
  fit_lag_model(filter(master, flat_class == "All Classes"), "hibor_1m_avg", "All Classes (1M HIBOR)"),
  fit_lag_model(filter(master, flat_class == "All Classes"), "effective_mortgage_rate", "All Classes (Effective H-Plan Rate)"),
  fit_lag_model(filter(master, flat_class == "Class A"), "hibor_1m_avg", "Class A - Small (<40 m2)"),
  fit_lag_model(filter(master, flat_class == "Class B"), "hibor_1m_avg", "Class B - Mass Market (40-69.9 m2)"),
  fit_lag_model(filter(master, flat_class == "Class D"), "hibor_1m_avg", "Class D - Large (100-159.9 m2)"),
  fit_lag_model(filter(master, flat_class == "Class E"), "hibor_1m_avg", "Class E - Luxury (>=160 m2)")
)

write_csv(lag_results, "outputs/lag_regression_results.csv")

cat("=== All Classes Distributed-Lag Results (1M HIBOR, Newey-West SEs) ===\n")
print(filter(lag_results, model == "All Classes (1M HIBOR)") %>%
  select(term, estimate, std_error_nw, p_value, significant_5pct, adj_r_squared, ljung_box_p))
cat("\n")

# 5. Granger Causality Check (3-month lag order)
granger_df <- all_df %>% drop_na(d_log_price, d_hibor_1m, d_eff_rate)
cat("=== Granger Causality Test: d_hibor_1m -> d_log_price (Order = 3) ===\n")
print(grangertest(d_log_price ~ d_hibor_1m, order = 3, data = granger_df))

cat("\n=== Granger Causality Test: d_eff_rate -> d_log_price (Order = 3) ===\n")
print(grangertest(d_log_price ~ d_eff_rate, order = 3, data = granger_df))

cat("\nSaved CSV outputs to outputs/ successfully.\n")