# =============================================================================
# 04_chart1.R  --  CHART 1: What is happening?
#                  Actual inflation vs. what the bond market expected
#
# PROJECT QUESTION
#   When US inflation surged (Apr 2021 - May 2023), which companies kept their
#   operating margins and which lost them?
#
# ROLE OF THIS SCRIPT IN THE STORY
#   Chart 1 sets the scene. It shows the inflation surge itself and, next to it,
#   what investors expected inflation to average over the following 10 years.
#   The surge window defined here (section 5) is reused by charts 2 and 3.
#
# INPUT   data/raw/fred_raw.csv   (written by R/01_pull_fred.R via the fredr package)
# OUTPUT  output/chart1.png
#
# HOW TO READ THIS SCRIPT
#   Sections run top to bottom: import -> quick exploration -> cleaning ->
#   integrity checks -> define the surge window -> chart. The checks print
#   tables on purpose, so a reviewer can see what was verified and why.
# =============================================================================

source("R/00_config.R")   # loads tidyverse; defines surge_start, surge_end, colors


# ---- 1. Import the FRED data -------------------------------------------------
# The data was pulled with code (R/01_pull_fred.R), not downloaded by hand, so
# the whole project can be re-run from scratch.
#   T10YIE   = 10-year breakeven inflation rate (daily, percent). It is the gap
#              between the regular 10-year Treasury yield and the inflation-
#              protected (TIPS) yield, i.e. a market-implied EXPECTATION of
#              average inflation over the next 10 years.
#   CPIAUCSL = Consumer Price Index, all urban consumers (monthly, index level).
#              This is ACTUAL, backward-looking inflation once converted to a
#              year-over-year percent change.

raw <- read_csv("data/raw/fred_raw.csv", show_col_types = FALSE)


# ---- 2. First look: coverage and missing values -------------------------------
# What to expect:
#   * T10YIE: about 3,100 daily rows. Roughly 11 NA per year are market
#     holidays (no trading, no value). These are normal, not errors.
#   * CPIAUCSL: one row per month, with exactly one NA (see section 3).

raw |>
  group_by(series_id) |>
  summarise(first = min(date), last = max(date),
            n = n(), missing = sum(is.na(value)))


# ---- 3. CPI: investigate the one missing month --------------------------------
# One CPI value is NA. Finding out why, before charting, matters because a
# silent gap would distort every calculation that uses neighbouring months.

raw |> filter(series_id == "CPIAUCSL", is.na(value))

# Finding: October 2025 is missing because the Bureau of Labor Statistics did
# not publish an October 2025 CPI after the federal government shutdown.
# Source: https://www.bls.gov/cpi/additional-resources/2025-federal-government-shutdown-impact-cpi-faq.htm
# Decision: do NOT interpolate. Year-over-year inflation is therefore undefined
# for Oct 2025 (no index value) and Oct 2026 (its comparison month is the
# missing one). The gap stays visible on the chart and is noted in the caption.


# ---- 4. Build the two series on a common monthly basis ----------------------
# 4a. CPI year-over-year, matched BY DATE (not by "12 rows back"). If a month is
#     missing, a row-offset method would silently compare the wrong months; a
#     date join returns NA instead.

cpi <- raw |> filter(series_id == "CPIAUCSL") |> select(date, cpi = value)

cpi_yoy <- cpi |>
  left_join(cpi |> transmute(date = date %m+% years(1), cpi_prev = cpi),
            by = "date") |>
  mutate(cpi_yoy = (cpi / cpi_prev - 1) * 100) |>
  select(date, cpi_yoy) |>
  filter(date >= as.Date("2015-01-01"))      # CPI was pulled from 2014 so Jan 2015 has a y/y value

# 4b. Breakeven: daily -> monthly average, so it lines up with monthly CPI.
#     Holiday NAs are ignored by the average.

be_monthly <- raw |>
  filter(series_id == "T10YIE") |>
  mutate(date = floor_date(date, "month")) |>
  group_by(date) |>
  summarise(breakeven = mean(value, na.rm = TRUE), .groups = "drop")

# 4c. Combine into one long table (one row per month per measure).
#     The current, incomplete month has breakeven data but no CPI yet, so
#     inner_join drops it.

chart1 <- cpi_yoy |>
  inner_join(be_monthly, by = "date") |>
  pivot_longer(c(cpi_yoy, breakeven), names_to = "measure", values_to = "pct")


# ---- 5. Integrity checks before charting -------------------------------------
# Check 1: the only NA values should be the two CPI gap months described above.
chart1 |> filter(is.na(pct))

# Check 2: both measures should have the same number of rows.
chart1 |> count(measure)

# Define the "surge window" by a rule, not by eye:
#   surge = the contiguous run of months where CPI year-over-year is above 4%.
# This lists every such run. One long run (2021-2023) should dominate, plus an
# isolated month in 2026 that is not part of the surge.
surge_runs <- cpi_yoy |>
  filter(!is.na(cpi_yoy)) |>
  arrange(date) |>
  mutate(hot = cpi_yoy > 4, run = consecutive_id(hot)) |>
  filter(hot) |>
  group_by(run) |>
  summarise(start = min(date), end = max(date), months = n(),
            peak_cpi = max(cpi_yoy), .groups = "drop")
print(surge_runs)

# The main surge is the run containing the highest reading. This must agree
# with the dates stored in R/00_config.R, which charts 2 and 3 also use.
surge_main <- surge_runs |> slice_max(peak_cpi, n = 1)
stopifnot(surge_main$start == surge_start,
          surge_main$end   == floor_date(surge_end, "month"))


# ---- 6. The chart -------------------------------------------------------------
# Story for this chart: actual inflation rose far above where the market
# expected it to settle. The title is built from the data so the numbers in it
# can never drift from what is plotted.

peak_cpi <- chart1 |> filter(measure == "cpi_yoy")   |> slice_max(pct, n = 1)
max_be   <- chart1 |> filter(measure == "breakeven") |> slice_max(pct, n = 1)
print(peak_cpi); print(max_be)    # read these before trusting the title

title_txt <- paste0("Inflation peaked at ", sprintf("%.1f", peak_cpi$pct),
                    "%, but 10-year inflation expectations peaked at only ",
                    sprintf("%.1f", max_be$pct), "%")

p1 <- ggplot(chart1, aes(date, pct, color = measure)) +
  annotate("rect", xmin = surge_start, xmax = surge_end,
           ymin = -Inf, ymax = Inf, fill = col_surge, alpha = 0.10) +
  geom_line(linewidth = 1.1, na.rm = TRUE) +    # na.rm: the CPI gaps show as breaks
  geom_point(data = peak_cpi, size = 3, show.legend = FALSE) +
  annotate("text", x = peak_cpi$date, y = peak_cpi$pct + 0.6,
           label = paste0(format(peak_cpi$date, "%b %Y"), ": ", sprintf("%.1f", peak_cpi$pct), "%"),
           color = col_cpi, fontface = "bold", size = 3.8) +
  scale_color_manual(
    values = c(cpi_yoy = col_cpi, breakeven = col_exp),
    labels = c(cpi_yoy = "Actual inflation (CPI, year over year)",
               breakeven = "Expected inflation, next 10 years (breakeven)")) +
  scale_y_continuous(labels = scales::label_percent(scale = 1)) +
  scale_x_date(date_breaks = "2 years", date_labels = "%Y") +
  labs(title = title_txt,
       subtitle = "Shaded: inflation surge (CPI above 4% year over year, Apr 2021 to May 2023). Expectations are monthly averages.",
       x = NULL, y = NULL, color = NULL,
       caption = paste("Source: FRED (CPIAUCSL, T10YIE); breakeven shown as monthly averages.",
                       "Gaps = months with no published CPI (Oct 2025 shutdown).")) +
  theme_minimal(base_size = 13) +
  theme(legend.position = "top", legend.justification = "left",
        plot.title.position = "plot",
        plot.title = element_text(face = "bold", size = 15),
        panel.grid.minor = element_blank())

p1
ggsave("output/chart1.png", p1, width = 10, height = 6, dpi = 200, bg = "white")

# Interpretation note: breakeven is a market-IMPLIED expectation. It also
# contains risk and liquidity premiums, so it is described as "expected
# inflation implied by bond prices", not as a forecast by "the market".
