# =============================================================================
# 08_eligibility_and_margins.R  --  Apply the pre-registered sample rule
#
# WHAT THIS SCRIPT DOES
#   Takes the random order drawn in R/07_select_sample.R and, sector by sector,
#   tests each candidate in draw order until 4 pass the DATA-ELIGIBILITY test.
#   A failing candidate is replaced by the next one in that sector's order.
#   For the companies that pass it builds the same quarterly margin table as the
#   four development companies.
#
# AMENDMENT (version 2)
#   The first run of this script (log kept in data/clean/eligibility_log_v1.csv)
#   rejected companies for reasons that were limits of the pipeline, not missing
#   data. Changes were made AFTER seeing which companies failed and BEFORE any
#   margin of a sample company was examined. They apply to every company alike:
#     1. Wider revenue tag list (adds the "IncludingAssessedTax" variant and
#        RegulatedAndUnregulatedOperatingRevenue, used by some utilities).
#     2. ONE primary revenue tag per company: the tag with the most quarters that
#        line up with operating income (ties: the larger total, since operating
#        income is earned on total revenues). Other tags only fill quarters the
#        primary tag is missing, because some companies switch tags between filings.
#        (The second run took the larger tag quarter by quarter; that was replaced
#        because tags with different definitions made the series alternate.)
#     3. The coverage test is tied to the analysis window: quarters must be
#        continuous from early 2018 through at least 2023-09-30 (the surge window
#        ends 2023-05). Later quarters are kept when they exist.
#     4. No missing values are allowed in the covered range.
#   Separately, R/02_sec_functions.R now uses the value AS FIRST REPORTED, so
#   quarterly and annual figures of a fiscal year come from the same filing version.
#
# DATA-ELIGIBILITY TEST (identical to the README; it never looks at margin levels
# or at how margins changed)
#   * the company's SEC company-facts file exists;
#   * it reports operating income (OperatingIncomeLoss) and at least one revenue
#     tag (one primary tag, gaps filled from others), with quarterly values
#     (reported, or derived for Q4);
#   * the joined quarters start by 2018-05-31 and run to at least 2023-09-30;
#   * consecutive quarter-ends are 80-105 days apart and no value is missing.
#
# INPUT    data/clean/sample_candidates.csv   (committed before any sample data was pulled)
# OUTPUTS  data/clean/eligibility_log.csv         every candidate tested, with its status
#          data/clean/sample_final.csv            the selected companies
#          data/clean/sample_quarterly_margins.csv
#          data/raw/sec_facts_extract.csv         the extracted SEC facts (compact dataset)
#
# NOTE ON RUNTIME AND FILES
#   Raw company-facts files are cached in data/raw/sec/ (not committed to Git, see
#   .gitignore); the compact extract above is. New downloads can take 10-20 minutes.
# =============================================================================

source("R/00_config.R")
source("R/02_sec_functions.R")   # get_facts(), extract_tag(), build_quarters()
dir.create("data/clean", recursive = TRUE, showWarnings = FALSE)
dir.create("data/raw",   recursive = TRUE, showWarnings = FALSE)

# Safeguard: the first run's log is the record of why the implementation changed.
stopifnot("Save the first run's log first: file.copy('data/clean/eligibility_log.csv', 'data/clean/eligibility_log_v1.csv')" =
            file.exists("data/clean/eligibility_log_v1.csv"))

OP_TAG       <- "OperatingIncomeLoss"
REV_TAGS     <- c("RevenueFromContractWithCustomerExcludingAssessedTax",
                  "RevenueFromContractWithCustomerIncludingAssessedTax",
                  "Revenues", "SalesRevenueNet",
                  "RegulatedAndUnregulatedOperatingRevenue")
START_DATE   <- as.Date("2018-01-01")
FIRST_OK     <- as.Date("2018-05-31")    # first quarter-end must be on or before this
LAST_OK      <- as.Date("2023-09-30")    # last quarter-end must be on or after this
N_PER_SECTOR <- 4


# ---- 1. Helpers ----------------------------------------------------------------

# Download (or read from cache); NULL if the company has no company-facts file.
safe_facts <- function(cik) {
  tryCatch(get_facts(cik), error = function(e) {
    unlink(file.path("data/raw/sec", sprintf("CIK%010d.json", as.integer(cik))))
    NULL
  })
}

# One tag -> one value per quarter from 2018 onward (NULL if the company never used it)
quarters_for <- function(f, tag) {
  d <- extract_tag(f, tag)
  if (is.null(d) || nrow(d) == 0) return(NULL)
  q <- build_quarters(d) |>
    select(-any_of("tag")) |>
    filter(end >= START_DATE)
  if (nrow(q) == 0) return(NULL)
  q
}

coverage <- function(ends) {
  ends <- sort(unique(ends))
  gaps <- as.integer(diff(ends))
  list(first = min(ends), last = max(ends), n = length(ends),
       min_gap = if (length(gaps)) min(gaps) else NA_integer_,
       max_gap = if (length(gaps)) max(gaps) else NA_integer_)
}

coverage_ok <- function(cov) {
  cov$first <= FIRST_OK && cov$last >= LAST_OK &&
    !is.na(cov$min_gap) && cov$min_gap >= 80 && cov$max_gap <= 105
}

# The eligibility test for one company. Returns the log row, and (if eligible)
# the margin table and the extracted SEC facts.
check_candidate <- function(cik) {
  fail <- function(status, detail = NA_character_) {
    list(log = tibble(status = status, detail = detail, rev_tag = NA_character_,
                      n_filled = NA_integer_, n_quarters = NA_integer_,
                      first_end = as.Date(NA), last_end = as.Date(NA)),
         margins = NULL, facts = NULL)
  }
  tryCatch({
    f <- safe_facts(cik)
    if (is.null(f)) return(fail("no_companyfacts"))
    
    op <- quarters_for(f, OP_TAG)
    if (is.null(op)) return(fail("no_operating_income"))
    
    rev_q <- map(set_names(REV_TAGS), \(t) quarters_for(f, t)) |> compact()
    if (length(rev_q) == 0) return(fail("no_revenue_tag"))
    
    # Choose ONE primary revenue tag: the tag with the most quarters that line up with
    # operating income (ties: the larger total). Other tags only fill quarters the
    # primary tag is missing, so the series does not switch between tags whose
    # definitions differ (for example total revenues vs revenue from contracts).
    n_match <- map_int(rev_q, \(q) sum(q$end %in% op$end))
    tot     <- map_dbl(rev_q, \(q) sum(q$val[q$end %in% op$end]))
    primary <- names(rev_q)[order(-n_match, -tot)][1]
    
    others <- rev_q[setdiff(names(rev_q), primary)]
    fill <- if (length(others) > 0) {
      list_rbind(others, names_to = "tag") |>
        filter(!end %in% rev_q[[primary]]$end) |>
        group_by(end) |> slice_max(val, n = 1, with_ties = FALSE) |> ungroup()
    } else {
      tibble(end = as.Date(character()), derived = logical(),
             val = numeric(), tag = character())
    }
    
    rev <- bind_rows(mutate(rev_q[[primary]], tag = primary), fill) |>
      transmute(end, derived, revenue = val, revenue_tag = tag) |>
      arrange(end)
    
    joined <- inner_join(rev, op |> select(end, op_income = val), by = "end") |>
      arrange(end)
    if (nrow(joined) == 0) return(fail("incomplete_quarters", "no overlapping quarters"))
    
    if (anyNA(joined$revenue) || anyNA(joined$op_income))
      return(fail("missing_values", "NA in revenue or operating income"))
    
    cv <- coverage(joined$end)
    if (!coverage_ok(cv))
      return(fail("incomplete_quarters",
                  sprintf("%s to %s, %d quarters, gaps %s-%s days",
                          cv$first, cv$last, cv$n, cv$min_gap, cv$max_gap)))
    
    list(log = tibble(status = "eligible", detail = NA_character_, rev_tag = primary,
                      n_filled = sum(joined$revenue_tag != primary),
                      n_quarters = cv$n, first_end = cv$first, last_end = cv$last),
         margins = joined |> select(end, revenue, derived, revenue_tag, op_income),
         facts   = bind_rows(c(map(unique(joined$revenue_tag), \(t) extract_tag(f, t)),
                               list(extract_tag(f, OP_TAG)))))
  }, error = function(e) fail("processing_error", conditionMessage(e)))
}


# ---- 2. Walk each sector's random order until 4 companies pass ---------------
candidates <- read_csv("data/clean/sample_candidates.csv", show_col_types = FALSE) |>
  arrange(sector, draw_order)

log_list <- list(); margin_list <- list(); facts_list <- list()

for (s in unique(candidates$sector)) {
  rows <- candidates |> filter(sector == s)
  n_ok <- 0
  for (i in seq_len(nrow(rows))) {
    if (n_ok >= N_PER_SECTOR) break
    r <- rows[i, ]
    message(sprintf("[%s] draw %d: %s (%s)", s, r$draw_order, r$name, r$ticker))
    res <- check_candidate(r$cik)
    
    log_list[[length(log_list) + 1]] <-
      bind_cols(r |> select(ticker, name, sector, sub_industry, cik, draw_order), res$log)
    
    if (res$log$status == "eligible") {
      n_ok <- n_ok + 1
      margin_list[[length(margin_list) + 1]] <- res$margins |>
        mutate(ticker = r$ticker, company = r$name, sector = r$sector, cik = r$cik,
               op_margin = op_income / revenue * 100,
               one_off = NA_real_,                 # no one-offs adjusted yet (see section 4)
               op_income_adj = op_income,
               op_margin_adj = op_margin)
      facts_list[[length(facts_list) + 1]] <- res$facts |>
        mutate(ticker = r$ticker, cik = r$cik)
    }
  }
  if (n_ok < N_PER_SECTOR)
    warning(sprintf("%s: only %d eligible companies found after exhausting the draw", s, n_ok))
}

eligibility_log <- list_rbind(log_list)
sample_margins  <- list_rbind(margin_list)
sample_facts    <- list_rbind(facts_list)
sample_final    <- eligibility_log |> filter(status == "eligible")


# ---- 3. The exclusion funnel ----------------------------------------------------
# How many candidates were tested, and why did the others fail? (Evidence for the
# README: the sample was built by a rule, and here is what the rule removed.)
funnel <- eligibility_log |>
  count(sector, status) |>
  pivot_wider(names_from = status, values_from = n, values_fill = 0)
print(funnel, width = Inf)

eligibility_log |>
  filter(status != "eligible") |>
  select(sector, ticker, name, draw_order, status, detail) |>
  print(n = Inf, width = Inf)

# Selected companies where some quarters were filled from a secondary revenue tag:
# review these against the income statement before using them.
sample_final |> filter(n_filled > 0) |>
  select(sector, ticker, name, rev_tag, n_filled, n_quarters) |>
  print(n = Inf, width = Inf)

# Structural checks, same as for the development companies
stopifnot(nrow(count(sample_margins, ticker, end) |> filter(n > 1)) == 0)
print(count(sample_final, sector))   # should be 4 per sector


# ---- 4. Save ---------------------------------------------------------------------
# One-off charges are NOT adjusted here. The anomaly screen is run on this table
# next (as in R/06_validation.R); any one-off must be verified in the company's
# own filing, logged, and only then adjusted.
write_csv(eligibility_log, "data/clean/eligibility_log.csv")
write_csv(sample_final,    "data/clean/sample_final.csv")
write_csv(sample_margins,  "data/clean/sample_quarterly_margins.csv")
write_csv(sample_facts,    "data/raw/sec_facts_extract.csv")