library(fredr)
library(tidyverse)

dir.create("data/raw", recursive = TRUE, showWarnings = FALSE)

# Pull one series and keep only the useful columns
pull_series <- function(id, start) {
  fredr(series_id = id, observation_start = as.Date(start)) |>
    select(date, series_id, value)
}

# CPI starts a year earlier so year-over-year change exists from 2015
raw <- bind_rows(
  pull_series("T10YIE",   "2015-01-01"),
  pull_series("CPIAUCSL", "2014-01-01")
)
write_csv(raw, "data/raw/fred_raw.csv")

# Save each series' definition (title, units, frequency) for the README
meta <- map_dfr(c("T10YIE", "CPIAUCSL"), fredr_series) |>
  select(any_of(c("id", "title", "units", "frequency",
                  "observation_start", "observation_end", "last_updated")))
write_csv(meta, "data/raw/fred_metadata.csv")