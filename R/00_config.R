library(tidyverse)
dir.create("output", showWarnings = FALSE)

surge_start <- as.Date("2021-04-01")   # CPI y/y above 4%, contiguous run
surge_end   <- as.Date("2023-05-31")

col_cpi   <- "#d62728"
col_exp   <- "#1f77b4"
col_surge <- "#d62728"