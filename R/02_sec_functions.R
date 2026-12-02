library(httr2)
library(tidyverse)

SEC_UA <- Sys.getenv("SEC_USER_AGENT")
if (SEC_UA == "") stop("Set SEC_USER_AGENT in your .Renviron, e.g. SEC_USER_AGENT=\"Syrelle Kaye Valiao syrellekaye@gmail.com\"")

get_facts <- function(cik) {
  cik10 <- sprintf("%010d", as.integer(cik))
  path  <- file.path("data/raw/sec", paste0("CIK", cik10, ".json"))
  if (!file.exists(path)) {
    dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
    request(paste0("https://data.sec.gov/api/xbrl/companyfacts/CIK", cik10, ".json")) |>
      req_user_agent(SEC_UA) |>
      req_perform(path = path)
    Sys.sleep(0.3)   # stay well under the SEC rate limit
  }
  jsonlite::read_json(path)
}

# Turn one tag's reported values into a tidy table (NULL if the company never used it)
extract_tag <- function(facts, tag, unit = "USD") {
  x <- facts$facts$`us-gaap`[[tag]]$units[[unit]]
  if (is.null(x)) return(NULL)
  map(x, \(r) tibble(
    start = r$start %||% NA_character_, end = r$end,
    val = as.numeric(r$val), form = r$form, fy = r$fy %||% NA,
    fp = r$fp %||% NA_character_, filed = r$filed,
    frame = r$frame %||% NA_character_
  )) |> list_rbind() |>
    mutate(across(c(start, end, filed), as.Date), tag = tag)
}

# Keep the first tag in the list that is still being reported recently
pick_tag <- function(f, tags) {
  for (t in tags) {
    d <- extract_tag(f, t)
    if (!is.null(d) && max(d$end) >= as.Date("2025-01-01")) return(d)
  }
  NULL
}

# Turn a tag's raw facts into one value per quarter
build_quarters <- function(d) {
  d <- d |>
    filter(!is.na(start)) |>
    mutate(days = as.integer(end - start)) |>
    arrange(filed) |>                               # CHANGED: earliest filing first
    distinct(start, end, .keep_all = TRUE)          # CHANGED: first-reported value wins
  
  q <- d |> filter(days >= 80, days <= 100) |>      # 3-month periods
    group_by(start) |>                              # CHANGED: one period per start date
    slice_max(days, n = 1, with_ties = FALSE) |>    #          (drops the stray 80-day row)
    ungroup()
  
  a <- d |> filter(days >= 350, days <= 380) |>     # full fiscal years
    distinct(end, .keep_all = TRUE)                 # earliest annual figure per year
  
  q4 <- map(seq_len(nrow(a)), \(i) {
    inside <- q |> filter(start >= a$start[i], end < a$end[i])
    if (nrow(inside) != 3) return(NULL)           # only derive if Q1-Q3 all exist
    tibble(start = max(inside$end) + 1, end = a$end[i],
           val = a$val[i] - sum(inside$val), derived = TRUE)
  }) |> list_rbind()
  
  bind_rows(q |> select(start, end, val) |> mutate(derived = FALSE), q4) |>
    arrange(end, derived) |>                      # CHANGED: reported (FALSE) sorts before derived (TRUE)
    distinct(end, .keep_all = TRUE) |>            # CHANGED: one row per quarter-end
    mutate(tag = first(d$tag))
}