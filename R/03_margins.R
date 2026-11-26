library(tidyverse)
source("R_02_sec_functions.R")
dir.create("data/clean", recursive = TRUE, showWarnings = FALSE)

ciks <- c(Walmart = 104169, PG = 80424, HomeDepot = 354950,
          Delta = 27904, Apple = 320193)

revenue_tags <- c("RevenueFromContractWithCustomerExcludingAssessedTax",
                  "Revenues", "SalesRevenueNet")

company_margin <- function(cik, name) {
  f   <- get_facts(cik)
  rev <- pick_tag(f, revenue_tags) |> build_quarters() |>
    select(end, revenue = val, derived, revenue_tag = tag)
  opi <- extract_tag(f, "OperatingIncomeLoss") |> build_quarters() |>
    select(end, op_income = val)
  inner_join(rev, opi, by = "end") |>
    mutate(company = name, op_margin = op_income / revenue * 100) |>
    filter(end >= as.Date("2018-01-01"))
}

margins <- imap(ciks, \(cik, name) company_margin(cik, name)) |> list_rbind()
write_csv(margins, "data/clean/quarterly_margins.csv")