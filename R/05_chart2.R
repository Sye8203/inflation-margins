# =============================================================================
# 05_chart2.R  --  CHART 2: Context. How did company margins move?
#
# ROLE IN THE STORY
#   Chart 1 showed that inflation surged far above expectations. Chart 2 asks
#   what happened inside companies: did operating margin (operating income /
#   revenue) hold up through the surge window, or did it get squeezed?
#
# DESIGN CHOICES (each is documented in R/06_validation.R)
#   * Operating margin, not gross margin: every company reports operating income.
#   * Trailing 4-quarter (TTM) margin: removes seasonality (e.g. holiday quarters).
#   * Two lines per company: REPORTED margin (matches the filings) and margin
#     EXCLUDING the one-off charges verified in the filings (P&G 2019 impairment,
#     Walmart 2022 legal settlements). Where there is no one-off they coincide.
#   * Delta is excluded: government payroll-support grants inside operating
#     income plus the pandemic swing make its margins non-comparable.
#
# INPUT   data/clean/quarterly_margins.csv
# OUTPUT  output/chart2.png
#         data/clean/excluded_companies.csv
#         data/clean/margin_change_by_company.csv   (feeds chart 3)
# =============================================================================

source("R/00_config.R")

margins <- read_csv("data/clean/quarterly_margins.csv", show_col_types = FALSE)


# ---- 1. Apply and record the Delta exclusion ----------------------------------
excluded <- tribble(
  ~company, ~reason, ~source,
  "Delta",
  "Government payroll-support grants (about $4.5B in the first nine months of 2021) were recognized inside operating income, on top of the 2020 pandemic collapse and rebound; margins in the surge window are not comparable",
  "Delta 10-Q for quarter ended 2021-09-30, income statement and payroll support note"
)
write_csv(excluded, "data/clean/excluded_companies.csv")

margins <- margins |>
  filter(!company %in% excluded$company) |>
  mutate(company = recode(company, PG = "Procter & Gamble", HomeDepot = "Home Depot"),
         company = factor(company, levels = c("Walmart", "Procter & Gamble",
                                              "Home Depot", "Apple"))) |>
  arrange(company, end)


# ---- 2. Safety check before any rolling calculation ---------------------------
# A trailing 4-quarter sum adds four consecutive rows, so a missing quarter would
# silently produce a wrong number. Quarters must be about 13-14 weeks apart.
gaps <- margins |>
  group_by(company) |>
  mutate(gap_days = as.integer(end - lag(end))) |>
  ungroup() |>
  filter(!is.na(gap_days))
stopifnot(all(gaps$gap_days >= 80 & gaps$gap_days <= 105))


# ---- 3. Trailing 4-quarter margin ---------------------------------------------
# cumsum(x) - lag(cumsum(x), 4) = sum of the latest four quarters. The first four
# rows per company have no full window and are dropped.
ttm_adj <- ttm |> select(company, end, adjusted)

notes <- tribble(
  ~company,           ~end,         ~label,
  "Procter & Gamble", "2019-06-30", "Excludes $8.3B\nShave Care impairment",
  "Walmart",          "2022-10-31", "Excludes $3.3B\nopioid settlements"
) |>
  mutate(end = as.Date(end),
         company = factor(company, levels = levels(ttm$company))) |>
  left_join(ttm_adj, by = c("company", "end"))

p2 <- ggplot(ttm_adj, aes(end, adjusted)) +
  annotate("rect", xmin = surge_start, xmax = surge_end,
           ymin = -Inf, ymax = Inf, fill = col_surge, alpha = 0.10) +
  geom_line(color = col_exp, linewidth = 1.2) +
  geom_point(data = notes, size = 2.5, color = "grey30") +
  geom_text(data = notes, aes(label = label), hjust = 0, nudge_x = 40,
            vjust = -0.5, size = 3, color = "grey30", lineheight = 0.9) +
  facet_wrap(~ company, scales = "free_y", ncol = 2) +
  scale_y_continuous(labels = scales::label_percent(scale = 1),
                     expand = expansion(mult = c(0.08, 0.2))) +
  scale_x_date(date_breaks = "2 years", date_labels = "%Y") +
  labs(title = "WRITE THIS AFTER YOU SEE THE FULL SAMPLE",
       subtitle = "Trailing 4-quarter operating margin, excluding verified one-off charges. Shaded: inflation surge. Each panel has its own scale.",
       x = NULL, y = NULL,
       caption = paste("Source: SEC XBRL company facts; one-offs verified in company filings.",
                       "Fiscal quarters are not calendar-aligned. Delta excluded (see README).")) +
  theme_minimal(base_size = 12) +
  theme(plot.title.position = "plot",
        plot.title = element_text(face = "bold", size = 15),
        strip.text = element_text(face = "bold"),
        panel.grid.minor = element_blank())
p2
ggsave("output/chart2.png", p2, width = 10, height = 7, dpi = 200, bg = "white")


# ---- 5. Numeric summary (raw material for chart 3) ----------------------------
# Median quarterly margin in the 2019 baseline year vs. the surge window.
# Medians, so one unusual quarter cannot dominate; shown reported and adjusted
# so a reader can see whether the conclusion depends on the one-off adjustments.
# 2019 is the baseline because 2020 is distorted by the pandemic.

change_tbl <- margins |>
  mutate(period = case_when(year(end) == 2019 ~ "base_2019",
                            end >= surge_start & end <= surge_end ~ "surge")) |>
  filter(!is.na(period)) |>
  group_by(company, period) |>
  summarise(median_adj = median(op_margin_adj),
            median_reported = median(op_margin),
            n = n(), .groups = "drop") |>
  pivot_wider(names_from = period, values_from = c(median_adj, median_reported, n)) |>
  mutate(change_pp_adj      = median_adj_surge - median_adj_base_2019,
         change_pp_reported = median_reported_surge - median_reported_base_2019)

print(change_tbl, width = Inf)
write_csv(change_tbl, "data/clean/margin_change_by_company.csv")
