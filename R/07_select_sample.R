# =============================================================================
# 07_select_sample.R  --  Who gets into the analysis? (decided BEFORE looking at margins)
#
# WHY THIS SCRIPT EXISTS
#   The first four companies (Walmart, P&G, Home Depot, Apple) were hand-picked.
#   A story about "who kept their margins" built on hand-picked companies can be
#   accused of choosing winners. This script replaces judgement with a written
#   rule: a stratified random draw from the S&P 500, fixed by a random seed, and
#   committed to Git BEFORE any margin is calculated for the new companies.
#
# THE RULE (also stated in the README)
#   1. Universe: current S&P 500 constituents (Wikipedia list, which includes each
#      company's SEC CIK and GICS sector).
#   2. Exclude Financials and Real Estate: operating income and revenue are not
#      comparable for banks, insurers and REITs.
#   3. Within each of the remaining 9 sectors, draw 10 candidates in random order
#      (fixed seed). The first 4 candidates in each sector that pass the DATA
#      eligibility test (script 08) are used; a company that fails is replaced by
#      the next candidate in that sector's draw order.
#   4. DATA eligibility = reports operating income and a revenue tag with a value
#      for every quarter from 2018 onward. It never depends on margin levels or
#      on the direction of margin changes.
#   5. Special situations found later (for example large government grants booked
#      inside operating income, as at Delta) are handled by the same documented
#      exclusion rule for every company, with the filing cited.
#
# KNOWN LIMITS (state them in the README)
#   * Survivorship: today's index members survived to today, so firms that failed
#     or were removed since 2018 are not in the universe.
#   * Index membership skews toward large companies.
#
# OUTPUT  data/raw/sp500_constituents_<date>.csv   (snapshot of the universe)
#         data/clean/sample_candidates.csv         (the random draw; commit this)
# =============================================================================

source("R/00_config.R")
source("R/02_sec_functions.R")    # provides SEC_UA, reused as a descriptive user agent
library(httr2)
library(rvest)

dir.create("data/raw",   recursive = TRUE, showWarnings = FALSE)
dir.create("data/clean", recursive = TRUE, showWarnings = FALSE)


# ---- 1. Download the S&P 500 list ---------------------------------------------
# Wikipedia can refuse requests that do not identify themselves (HTTP 403), so the
# request carries a descriptive user agent, as the SEC requests do.

url  <- "https://en.wikipedia.org/wiki/List_of_S%26P_500_companies"
page <- request(url) |> req_user_agent(SEC_UA) |> req_perform() |> resp_body_html()

# The first "wikitable" on the page is the list of current constituents.
sp500 <- page |> html_elements("table.wikitable") |> pluck(1) |> html_table()

# Column names have changed over the years, so check the ones we rely on.
stopifnot(all(c("Symbol", "Security", "GICS Sector", "CIK") %in% names(sp500)))


# ---- 2. Tidy the universe -----------------------------------------------------
# Three companies list two share classes, so one company can appear twice;
# keep one row per CIK. Then drop Financials and Real Estate (rule 2).

universe <- sp500 |>
  transmute(ticker = Symbol, name = Security,
            sector = `GICS Sector`, cik = as.integer(CIK)) |>
  distinct(cik, .keep_all = TRUE)

write_csv(universe, paste0("data/raw/sp500_constituents_", Sys.Date(), ".csv"))

eligible_universe <- universe |> filter(!sector %in% c("Financials", "Real Estate"))

count(universe, sector)             # sanity check: 11 sectors, roughly 500 companies
nrow(universe)


# ---- 3. The random draw (rule 3) ----------------------------------------------
# The seed is fixed and recorded so the draw can be reproduced from the saved
# snapshot. Do NOT re-run with a different seed after looking at any results.

SEED <- 20261130
set.seed(SEED)

candidates <- eligible_universe |>
  group_by(sector) |>
  slice_sample(n = 10) |>
  mutate(draw_order = row_number()) |>
  ungroup() |>
  arrange(sector, draw_order)

print(candidates, n = Inf)
count(candidates, sector)           # expect 9 sectors x 10 candidates

write_csv(candidates, "data/clean/sample_candidates.csv")
