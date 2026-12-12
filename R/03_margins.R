library(tidyverse)
source("R/02_sec_functions.R")                          # CHANGED: new path
dir.create("data/clean", recursive = TRUE, showWarnings = FALSE)

ciks <- c(Walmart = 104169, PG = 80424, HomeDepot = 354950,
          Delta = 27904, Apple = 320193)

revenue_tags <- c("RevenueFromContractWithCustomerExcludingAssessedTax",
                  "Revenues", "SalesRevenueNet")

# CHANGED: Walmart's total revenues use the "Revenues" tag
tag_override <- list(Walmart = c("Revenues", revenue_tags))

company_margin <- function(cik, name) {
  f    <- get_facts(cik)
  tags <- tag_override[[name]] %||% revenue_tags         # CHANGED
  rev  <- pick_tag(f, tags) |> build_quarters() |>       # CHANGED
    select(end, revenue = val, derived, revenue_tag = tag)
  opi <- extract_tag(f, "OperatingIncomeLoss") |> build_quarters() |>
    select(end, op_income = val)
  inner_join(rev, opi, by = "end") |>
    mutate(company = name, op_margin = op_income / revenue * 100) |>
    filter(end >= as.Date("2018-01-01"))
}

margins <- imap(ciks, \(cik, name) company_margin(cik, name)) |> list_rbind()

# Verified one-off charges (each checked against the company's own filing)
one_offs <- tribble(
  ~company,  ~end,         ~amount, ~description,                                                        ~source,
  "PG",      "2019-06-30", 8.3e9,   "Non-cash Shave Care goodwill and Gillette intangible impairment",   "P&G FY2019 10-K, Summary of 2019 Results",
  "Walmart", "2022-10-31", 3.3e9,   "Opioid-related legal settlements",                                  "Walmart 10-Q for quarter ended 2022-10-31, MD&A"
) |> mutate(end = as.Date(end))
write_csv(one_offs, "data/clean/one_off_charges.csv")

margins <- margins |>
  left_join(one_offs |> select(company, end, one_off = amount),
            by = c("company", "end")) |>
  mutate(op_income_adj = op_income + coalesce(one_off, 0),
         op_margin_adj = op_income_adj / revenue * 100)

write_csv(margins, "data/clean/quarterly_margins.csv")