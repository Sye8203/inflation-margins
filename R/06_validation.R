# =============================================================================
# 06_validation.R  --  "Can you get the data right?"
#
# WHY THIS SCRIPT EXISTS
#   Charts 2 and 3 are only as good as the SEC numbers behind them. This script
#   is the evidence trail: what was checked, against what, and what was decided.
#   Each section follows the same pattern: a check, what it showed, the decision.
#
# INPUTS   data/clean/quarterly_margins.csv   (built by R/03_margins.R)
#          data/raw/sec/*.json                (cached SEC company-facts files)
# OUTPUTS  data/clean/tag_audit.csv
#          data/clean/check_annual_totals.csv
#          data/clean/check_reported_quarters.csv
#          data/clean/flagged_quarters.csv
#
# SECTIONS
#   1. Which XBRL tags does each company use?              (tag audit)
#   2. Is the quarterly table structurally sound?          (duplicates, gaps)
#   3. Walmart: which of two revenue tags is correct?
#   4. Does the pipeline reproduce the companies' own filings?
#   5. One-off charges and the Delta exclusion
#   6. Screen for other suspicious quarters
# =============================================================================

source("R/00_config.R")
source("R/02_sec_functions.R")    # get_facts(), extract_tag(), pick_tag(), build_quarters()
dir.create("data/clean", recursive = TRUE, showWarnings = FALSE)

margins <- read_csv("data/clean/quarterly_margins.csv", show_col_types = FALSE)

ciks <- c(Walmart = 104169, PG = 80424, HomeDepot = 354950,
          Delta = 27904, Apple = 320193)


# ---- 1. Tag audit: how does each company label revenue and operating income? -
# Different companies (and the same company in different years) report the same
# thing under different XBRL tags. Before writing any extraction logic, list
# which candidate tags exist for each company and over what dates.

candidates <- c("Revenues",
                "RevenueFromContractWithCustomerExcludingAssessedTax",
                "SalesRevenueNet", "OperatingIncomeLoss",
                "GrossProfit", "CostOfRevenue", "CostOfGoodsAndServicesSold")

audit <- imap(ciks, \(cik, name) {
  f <- get_facts(cik)                      # reads the cached JSON when available
  map(candidates, \(t) {
    d <- extract_tag(f, t)
    if (is.null(d)) return(NULL)           # company never used this tag
    tibble(company = name, entity = f$entityName, tag = t,
           rows = nrow(d), first_end = min(d$end), last_end = max(d$end))
  }) |> list_rbind()
}) |> list_rbind()

print(audit, n = Inf, width = Inf)
write_csv(audit, "data/clean/tag_audit.csv")

# What this showed:
#  * Every entity name matched the intended company, so the CIK numbers are right.
#  * All five report OperatingIncomeLoss, so OPERATING margin is the one measure
#    that works for the whole basket. Gross margin was rejected as the main
#    measure because Delta reports no cost-of-sales line.
#  * The older revenue tag (SalesRevenueNet) stops in 2018 for most companies;
#    its replacement runs to 2026. Pipeline rule: use the first tag in this order
#    that is still being reported: RevenueFromContract..., Revenues, SalesRevenueNet.


# ---- 2. Structural checks on the quarterly table ------------------------------
# Check A: one row per company per quarter-end. A first version of the pipeline
# produced duplicated Q4 rows in early years (the annual figure appeared twice
# with start dates a day apart). After the fix in build_quarters() this must be empty.

dups <- margins |> count(company, end) |> filter(n > 1)
print(dups)
stopifnot(nrow(dups) == 0)

# Check B: rows per company (about 35 quarters for 2018 onward; Home Depot has
# one more because it has already reported a later quarter).
margins |> count(company)

# Check C: quarters should be roughly 91 days apart. Anything outside 80-105
# days means a missing or overlapping quarter, which would break any rolling sum.
margins |>
  group_by(company) |> arrange(end, .by_group = TRUE) |>
  mutate(gap_days = as.integer(end - lag(end))) |>
  filter(gap_days < 80 | gap_days > 105) |>
  print(n = Inf)


# ---- 3. Walmart: two revenue tags, which one to use? --------------------------
# Walmart reports both "Revenues" and "RevenueFromContract...". They are not the
# same number. The `days` column shows the period length: ~91 = one quarter,
# ~272 = nine months year-to-date, ~364 = full fiscal year.

f_wmt <- get_facts(ciks[["Walmart"]])

bind_rows(extract_tag(f_wmt, "Revenues"),
          extract_tag(f_wmt, "RevenueFromContractWithCustomerExcludingAssessedTax")) |>
  filter(end %in% as.Date(c("2022-10-31", "2023-01-31")), !is.na(start)) |>
  mutate(days = as.integer(end - start), val_bn = val / 1e9) |>
  distinct(tag, start, end, days, val_bn) |>
  arrange(end, days, tag) |>
  print(width = Inf)

# What this showed: for FY2023, "RevenueFromContract..." is about $606B (net
# sales) and "Revenues" is about $611B (total revenues, i.e. net sales plus
# membership and other income). Operating income is earned on TOTAL revenues,
# so the correct denominator is "Revenues". This is applied in R/03_margins.R
# through `tag_override`. (Walmart's Q4 is never reported on its own: it is
# derived as full year minus Q1-Q3, which is why only 91- and 272-day rows appear.)


# ---- 4. Does the pipeline reproduce the companies' own filings? ---------------
# 4a. Four quarters should add up to the fiscal-year totals in the 10-K. This also
#     tests the derived Q4 logic, because Q4 is what makes the quarters add up.
#     Figures in $ millions. Fill the Walmart filing values from its fiscal 2023
#     10-K once checked (left NA until then).

annual_check <- function(co, from, to, filing_rev, filing_oi, src) {
  margins |>
    filter(company == co, end >= from, end <= to) |>
    summarise(company = co, quarters = n(),
              pipeline_revenue_m   = sum(revenue) / 1e6,
              pipeline_op_income_m = sum(op_income) / 1e6) |>
    mutate(filing_revenue_m = filing_rev, filing_op_income_m = filing_oi,
           source = src)
}

annual <- bind_rows(
  annual_check("PG", "2018-09-30", "2019-06-30", 67684, 5487,
               "P&G FY2019 10-K, Summary of 2019 Results (net sales, operating income)"),
  annual_check("Walmart", "2022-04-30", "2023-01-31", 611289, 20428,
               "Walmart FY2023 10-K (to be filled)")
)
print(annual)
write_csv(annual, "data/clean/check_annual_totals.csv")

# 4b. Individual REPORTED (not derived) quarters compared with the 10-Q.
#     $ millions, read directly from each filing's income statement.

filing_quarters <- tribble(
  ~company,  ~end,         ~filing_revenue_m, ~filing_op_income_m, ~source,
  "Delta",   "2021-09-30", 9154,              2205, "Delta 10-Q, quarter ended 2021-09-30",
  "Walmart", "2022-10-31", NA,                2695, "Walmart 10-Q, quarter ended 2022-10-31",
  "Walmart", "2021-10-31", NA,                5792, "Walmart 10-Q, prior-year column"
) |> mutate(end = as.Date(end))

quarter_check <- filing_quarters |>
  left_join(margins |> transmute(company, end,
                                 pipeline_revenue_m   = revenue / 1e6,
                                 pipeline_op_income_m = op_income / 1e6),
            by = c("company", "end")) |>
  mutate(op_income_diff_m = pipeline_op_income_m - filing_op_income_m)

print(quarter_check)     # op_income_diff_m should be ~0 (rounding only)
write_csv(quarter_check, "data/clean/check_reported_quarters.csv")


# ---- 5. One-off charges, and why Delta is excluded ---------------------------
# Reported operating margin includes one-time items that have nothing to do with
# inflation. Rule applied across the project:
#   1. Reported figures are the default (they match the filings).
#   2. Adjust ONLY items verified in the company's own filing; log each one
#      (company, quarter, amount, source) in data/clean/one_off_charges.csv.
#   3. Compare periods with medians (robust to one bad quarter), and show the
#      version excluding identified one-offs as a robustness check.
#   4. Limit: only identified one-offs can be adjusted, which is why section 6
#      screens for others.

one_offs <- read_csv("data/clean/one_off_charges.csv", show_col_types = FALSE)
print(one_offs)

# Effect of the two verified adjustments on the margin:
#   P&G, quarter ended 2019-06-30: -30.4% reported -> 18.2% adjusted
#     ($8.3B non-cash Shave Care goodwill and Gillette intangible impairment)
#   Walmart, quarter ended 2022-10-31: 1.76% reported -> 3.92% adjusted
#     ($3.3B opioid-related legal settlements)
margins |>
  filter(!is.na(one_off)) |>
  select(company, end, op_margin, op_margin_adj)

# Delta is EXCLUDED from the main comparison rather than adjusted.
# Evidence: Delta's 10-Q for the quarter ended 2021-09-30 shows "Government
# grant recognition" of $1,822M as a reduction of operating expense, i.e. inside
# operating income. Operating income was $2,205M on revenue of $9,154M (24.1%);
# without the grant it would be $383M (about 4.2%). Payroll-support grants of
# about $4.5B were recognized in the first nine months of 2021, on top of the
# 2020 pandemic collapse and rebound, so Delta's margins inside the surge window
# are not comparable with the other companies. It stays in the raw data.

delta_q3_2021 <- tibble(
  reported_op_income_m = 2205, grant_m = 1822, revenue_m = 9154
) |>
  mutate(reported_margin = reported_op_income_m / revenue_m * 100,
         margin_without_grant = (reported_op_income_m - grant_m) / revenue_m * 100)
print(delta_q3_2021)


# ---- 6. Screen for other suspicious quarters ---------------------------------
# P&G and Walmart were found by looking. With more companies that will not
# scale, so a simple rule flags quarters for a human to check.
# Rule: a quarter is flagged when its adjusted margin differs by more than 1.5
# percentage points from BOTH the same quarter a year earlier and a year later,
# in the same direction. Comparing with the same quarter in neighbouring years
# cancels out seasonality. (A first version compared each quarter with the
# neighbouring quarters; it flagged ordinary seasonality and was replaced.)
# The 1.5-point threshold is a judgement call, not a standard.

flags <- margins |>
  group_by(company) |> arrange(end, .by_group = TRUE) |>
  mutate(prev = lag(op_margin_adj, 4), nxt = lead(op_margin_adj, 4),
         d_prev = op_margin_adj - prev, d_next = op_margin_adj - nxt) |>
  ungroup() |>
  filter(!is.na(prev), !is.na(nxt),
         abs(d_prev) > 1.5, abs(d_next) > 1.5,
         sign(d_prev) == sign(d_next)) |>
  select(company, end, op_margin_adj, prev, nxt, d_prev, d_next)

print(flags, n = Inf)
write_csv(flags, "data/clean/flagged_quarters.csv")

# Only flags inside the 2019 baseline year or the surge window can affect the
# comparison in chart 3, so these are the ones that need a decision.
flags |>
  filter(year(end) == 2019 | (end >= surge_start & end <= surge_end)) |>
  select(company, end, op_margin_adj, prev, nxt)

# What this showed: no unexplained flags for Walmart or Home Depot after the
# adjustments; Apple's flags reflect its rising margin and its strong holiday
# quarter; P&G's flags fall outside the baseline year and the surge window;
# most remaining flags are Delta, which is excluded for the reason in section 5.
# Limitation: the rule compares only with the same quarter one year before and
# after, so two consecutive odd years could slip through.
