suppressPackageStartupMessages({
  library(DBI)
  library(RSQLite)
  library(dplyr)
  library(tidyr)
  library(readr)
  library(ggplot2)
  library(scales)
})

dir.create("outputs/charts", recursive = TRUE, showWarnings = FALSE)

# Load data from SQLite & Step 1 outputs
con <- dbConnect(SQLite(), "data/processed/hk_property.db")
master <- dbGetQuery(con, "SELECT * FROM vw_property_hibor_master") %>%
  mutate(date = as.Date(paste0(year_month, "-01"))) %>%
  arrange(flat_class, date)
dbDisconnect(con)

lag_results <- read_csv("outputs/lag_regression_results.csv", show_col_types = FALSE)

# Shared clean theme
theme_portfolio <- function() {
  theme_minimal(base_size = 11) +
    theme(
      plot.title = element_text(face = "bold", size = 13, color = "#1B2631"),
      plot.subtitle = element_text(size = 10, color = "#566573", margin = margin(b = 10)),
      plot.caption = element_text(size = 8.5, color = "#7F8C8D", hjust = 0),
      legend.position = "top",
      legend.title = element_blank(),
      panel.grid.minor = element_blank(),
      strip.text = element_text(face = "bold", size = 10)
    )
}

# ---------------------------------------------------------
# Chart 1: Macro Regime Overview (Price Index vs. Rates)
# ---------------------------------------------------------
macro <- master %>% filter(flat_class == "All Classes")
scale_factor <- max(macro$price_index, na.rm = TRUE) / max(macro$hibor_1m_avg, na.rm = TRUE) * 0.9

p1 <- ggplot(macro, aes(x = date)) +
  geom_vline(xintercept = as.Date("2021-09-01"), linetype = "dashed", color = "#7F8C8D", linewidth = 0.5) +
  geom_vline(xintercept = as.Date("2024-02-01"), linetype = "dashed", color = "#7F8C8D", linewidth = 0.5) +
  geom_line(aes(y = price_index, color = "RVD Price Index (Left)"), linewidth = 1.1) +
  geom_line(aes(y = hibor_1m_avg * scale_factor, color = "1M HIBOR Monthly Avg (Right)"), linewidth = 0.85, alpha = 0.85) +
  geom_line(aes(y = effective_mortgage_rate * scale_factor, color = "Effective H-Plan Cap Rate (Right)"),
            linewidth = 0.9, linetype = "longdash") +
  annotate("text", x = as.Date("2021-07-01"), y = max(macro$price_index, na.rm = TRUE) * 0.98,
           label = "2021 Peak", hjust = 1, size = 3, color = "#566573") +
  annotate("text", x = as.Date("2024-04-01"), y = max(macro$price_index, na.rm = TRUE) * 0.98,
           label = "2024 Stamp Duty\nRemoval", hjust = 0, size = 3, color = "#566573") +
  scale_y_continuous(
    name = "RVD Price Index (1999 = 100)",
    sec.axis = sec_axis(~ . / scale_factor, name = "Interest Rate (%)", labels = function(x) paste0(round(x, 1), "%"))
  ) +
  scale_x_date(date_breaks = "2 years", date_labels = "%Y") +
  scale_color_manual(values = c(
    "RVD Price Index (Left)" = "#1F4E79",
    "1M HIBOR Monthly Avg (Right)" = "#D95F02",
    "Effective H-Plan Cap Rate (Right)" = "#7570B3"
  )) +
  labs(
    title = "Hong Kong Home Prices vs. 1M HIBOR & Effective Mortgage Rate (2015-2026)",
    subtitle = "Prime-linked H-plan caps flattened actual borrower costs during the 2023-2024 HIBOR surge",
    x = NULL,
    caption = "Source: Rating and Valuation Department (RVD) & HKMA Daily HIBOR Fixing API"
  ) +
  theme_portfolio()

ggsave("outputs/charts/01_macro_regime.png", p1, width = 9.5, height = 5.2, dpi = 300, bg = "white")

# ---------------------------------------------------------
# Chart 2: Carry Spread Tracker (Class A Mass-Market Benchmark)
# ---------------------------------------------------------
carry_a <- master %>%
  filter(flat_class == "Class A", !is.na(carry_spread_eff))

p2 <- ggplot(carry_a, aes(x = date, y = carry_spread_eff)) +
  geom_ribbon(aes(ymin = 0, ymax = pmax(carry_spread_eff, 0)), fill = "#2E8B57", alpha = 0.35) +
  geom_ribbon(aes(ymin = pmin(carry_spread_eff, 0), ymax = 0), fill = "#C0392B", alpha = 0.35) +
  geom_hline(yintercept = 0, color = "#1B2631", linewidth = 0.7) +
  geom_line(color = "#1B2631", linewidth = 0.85) +
  scale_x_date(date_breaks = "2 years", date_labels = "%Y") +
  scale_y_continuous(labels = function(x) paste0(ifelse(x > 0, "+", ""), sprintf("%.1f%%", x))) +
  labs(
    title = "Class A Gross Rental Yield Minus Effective H-Plan Mortgage Rate",
    subtitle = "Green = positive carry (yield exceeds borrowing cost); Red = negative carry (cash-flow deficit)",
    x = NULL,
    y = "Carry Spread (Percentage Points)",
    caption = "Source: RVD Private Property Market Yields (Class A, <40 m2) & HKMA HIBOR | Effective rate = min(1M HIBOR + 1.3%, Cap)"
  ) +
  theme_portfolio()

ggsave("outputs/charts/02_carry_spread.png", p2, width = 9.5, height = 5.0, dpi = 300, bg = "white")

# ---------------------------------------------------------
# Chart 3: Distributed-Lag Coefficients (95% Newey-West CIs)
# ---------------------------------------------------------
lag_plot_df <- lag_results %>%
  filter(model == "All Classes (1M HIBOR)", term != "(Intercept)") %>%
  mutate(
    lag_num = as.integer(gsub("lag", "", term)),
    lag_label = factor(paste0("Lag ", lag_num, "m"), levels = paste0("Lag ", 0:6, "m"))
  )

p3 <- ggplot(lag_plot_df, aes(x = lag_label, y = estimate, color = significant_5pct)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "#566573", linewidth = 0.6) +
  geom_errorbar(aes(ymin = conf_low, ymax = conf_high), width = 0.18, linewidth = 0.9) +
  geom_point(size = 3.2) +
  scale_color_manual(
    values = c("Yes" = "#C0392B", "No" = "#2C3E50"),
    labels = c("Yes" = "Statistically Significant (p < 0.05)", "No" = "Not Significant (p >= 0.05)")
  ) +
  labs(
    title = "Impact of a +1 pp Monthly 1M HIBOR Shock on Home Price Momentum",
    subtitle = "Distributed-lag OLS coefficients with 95% Newey-West (HAC) confidence intervals (All Classes)",
    x = "Months After 1M HIBOR Change",
    y = "Monthly Log Price Return Impact (%)",
    caption = "Source: Author's R estimation on stationary first-differenced series (2015-2026)"
  ) +
  theme_portfolio()

ggsave("outputs/charts/03_lag_coefficients.png", p3, width = 9.0, height = 5.0, dpi = 300, bg = "white")

# ---------------------------------------------------------
# Chart 4: Flat Class A-E Sensitivity (Rebased to 2015-01 = 100)
# ---------------------------------------------------------
class_df <- master %>%
  filter(flat_class != "All Classes") %>%
  group_by(flat_class) %>%
  mutate(price_rebased = price_index / first(price_index) * 100) %>%
  ungroup()

p4 <- ggplot(class_df, aes(x = date, y = price_rebased, color = flat_class)) +
  geom_hline(yintercept = 100, linetype = "dotted", color = "#7F8C8D") +
  geom_line(linewidth = 0.95, show.legend = FALSE) +
  facet_wrap(~ flat_class, ncol = 3) +
  scale_x_date(date_breaks = "3 years", date_labels = "%Y") +
  scale_color_brewer(palette = "Dark2") +
  labs(
    title = "Price Cycle Comparison Across Hong Kong Flat Classes (2015-2026)",
    subtitle = "Each RVD flat class rebased to January 2015 = 100 to compare peak gains and post-2021 drawdowns",
    x = NULL,
    y = "Price Index (Jan 2015 = 100)",
    caption = "Source: RVD Private Domestic Price Indices (Class A <40 m2 to Class E >=160 m2)"
  ) +
  theme_portfolio()

ggsave("outputs/charts/04_class_sensitivity.png", p4, width = 9.5, height = 5.6, dpi = 300, bg = "white")

cat("Saved all 4 charts to outputs/charts/ successfully.\n")