# Inflation and profit margins: who held up?

**Question:** When US inflation surged between April 2021 and May 2023, which
companies kept their operating margins and which lost them?

This project combines macro data from FRED with company-level data from SEC
filings (XBRL company facts), pulled, cleaned and charted entirely in R.

**Status: work in progress.** Chart 1 is final. The SEC pipeline is built and
validated on four companies; the sample is being expanded using a pre-registered
rule (see *Sample selection*). Charts 2 and 3 will be finalized on the full sample.

## The story in three charts
1. **What is happening (FRED):** actual inflation (CPI, year over year) versus the
   market's expected 10-year inflation (breakeven). CPI peaked at 9.0% in June 2022,
   while the highest monthly average of expected inflation was 2.9% (April 2022).
2. **Context (SEC):** trailing 4-quarter operating margin by company, with the surge
   window shaded. *(Draft on four companies.)*
3. **Implication:** which companies held or lost margin between the 2019 baseline and
   the surge window. *(Not yet built.)*

## Repository layout
| Path | What it does |
|---|---|
| `R/00_config.R` | Shared settings: surge window dates, chart colors |
| `R/01_pull_fred.R` | Pulls `T10YIE` and `CPIAUCSL` with `fredr` |
| `R/02_sec_functions.R` | SEC helpers: cached download, tag extraction, quarter building (incl. Q4) |
| `R/03_margins.R` | Builds the quarterly operating margin table; applies verified one-off adjustments |
| `R/04_chart1.R` | Chart 1, with integrity checks and the surge-window rule |
| `R/05_chart2.R` | Chart 2 draft and the margin-change table |
| `R/06_validation.R` | Evidence the data is right: tag audit, structural checks, reconciliation to filings, anomaly screen |
| `R/07_select_sample.R` | Pre-registered random draw of companies from the S&P 500 |
| `data/raw/` | Raw FRED pull and SEC company facts (as downloaded) |
| `data/clean/` | Cleaned quarterly margins, audit and check tables, one-off and exclusion logs |
| `output/` | Chart images |

## Data sources
- **FRED** (St. Louis Fed): `T10YIE` (10-year breakeven inflation rate, daily) and
  `CPIAUCSL` (CPI for all urban consumers, monthly), pulled with the `fredr` package.
- **SEC EDGAR** XBRL company facts API (`data.sec.gov`): revenue and operating income
  by quarter.
- **Wikipedia** list of S&P 500 companies (ticker, sector, CIK), used only to select
  the sample.

## How to run
1. Get a free FRED API key and add `FRED_API_KEY=...` to your user-level `.Renviron`.
2. Add `SEC_USER_AGENT="Your Name you@email.com"` to the same file (the SEC requires
   automated requests to identify themselves). Restart R afterwards.
3. Open `Economy.Rproj` so the working directory is the project folder, then run the
   scripts in `R/` in numeric order (`source("R/01_pull_fred.R")`, and so on).

Keys are never stored in the repository.

## Method and decisions
- **Measure:** operating margin = operating income / revenue. Gross margin was rejected
  as the main measure because not every company reports cost of sales (Delta does not).
- **Trailing 4-quarter margin** is used in charts to remove seasonality.
- **Surge window:** the contiguous run of months with CPI year over year above 4%,
  April 2021 to May 2023 (26 months). `04_chart1.R` derives it and stops if it
  disagrees with the dates in `00_config.R`. An isolated May 2026 reading is not part of it.
- **Baseline:** calendar year 2019 (2020 is distorted by the pandemic). Periods are
  compared with medians of quarterly margins, which one unusual quarter cannot dominate.
- **Revenue tags:** companies report revenue under different XBRL tags. The pipeline uses
  the first tag in this order that is still current: `RevenueFromContract...`,
  `Revenues`, `SalesRevenueNet`. Walmart is overridden to `Revenues` (total revenues),
  because operating income includes membership income.
- **Q4 values:** companies file no standalone Q4, so it is derived as the full year minus
  Q1 to Q3 (a reported Q4 is used when available). Duplicate and overlapping periods are
  removed (latest filing wins; one row per quarter-end).
- **Fiscal calendars** differ by company and are not aligned to calendar quarters; charts
  use each company's actual quarter-end dates.

## Verification (see `R/06_validation.R`)
- **Four quarters add up to the filings:** P&G fiscal 2019 (net sales $67,684M, operating
  income $5,487M, per its 10-K) and Walmart fiscal 2023 (total revenues $611,289M,
  operating income $20,428M, per its 10-K) both match the pipeline exactly.
- **Single reported quarters match the 10-Qs:** Delta (quarter ended 2021-09-30) and
  Walmart (quarters ended 2022-10-31 and 2021-10-31); the operating income difference is zero.
- **Structure:** no duplicate quarter-ends; no gaps outside 80 to 105 days between quarters.
- **Anomaly screen:** a quarter is flagged when its adjusted margin differs by more than
  1.5 percentage points from the same quarter a year earlier and a year later, in the same
  direction (this cancels seasonality). The threshold is a judgement call. Flags are in
  `data/clean/flagged_quarters.csv`.

## One-off charges (reported figures are the default)
Only items verified in the company's own filing are adjusted, and each is logged in
`data/clean/one_off_charges.csv`:

| Company | Quarter ended | Amount | What it was | Source |
|---|---|---|---|---|
| Procter & Gamble | 2019-06-30 | $8.3B | Non-cash Shave Care goodwill and Gillette intangible impairment | P&G fiscal 2019 10-K |
| Walmart | 2022-10-31 | $3.3B | Opioid-related legal settlements | Walmart 10-Q for the quarter, and fiscal 2023 10-K |

Effect on the margin of the flagged quarter: P&G -30.4% reported, 18.2% adjusted;
Walmart 1.76% reported, 3.92% adjusted. Charts show the adjusted line; comparisons use
medians, which give the same result with or without the adjustments.

## Excluded company
**Delta Air Lines** is excluded from the comparison (`data/clean/excluded_companies.csv`).
Its 10-Q for the quarter ended 2021-09-30 shows $1,822M of government grant recognition
inside operating income: reported operating income was $2,205M on $9,154M revenue (24.1%);
without the grant it would be $383M (about 4.2%). Payroll-support grants of about $4.5B were
recognized in the first nine months of 2021, on top of the 2020 pandemic collapse and
rebound, so its margins in the surge window are not comparable. It stays in the raw data.

## Missing CPI month
October 2025 CPI was not published by the Bureau of Labor Statistics because of the federal
government shutdown, so year-over-year inflation is undefined for October 2025 and October
2026. These months are left blank, not interpolated.
Source: https://www.bls.gov/cpi/additional-resources/2025-federal-government-shutdown-impact-cpi-faq.htm

## Sample selection
*(In progress: this rule is written down before margins are calculated for the sample companies.)*

**Universe:** current S&P 500 constituents (Wikipedia list, with SEC CIK, GICS sector and
sub-industry). Excluded before the draw:
- Financials and Real Estate, where operating income and revenue are not comparable.
- Industries shut down or heavily disrupted by the pandemic, by exact GICS sub-industry:
  Passenger Airlines, Casinos & Gaming, and Hotels, Resorts & Cruise Lines (which also
  includes hotel chains and online travel platforms). 14 companies are removed this way
  (listed in `data/clean/excluded_by_industry.csv`). This is an industry-level rule, fixed
  before any financial data was seen.
  
**Draw:** within each of the 9 remaining sectors, all companies are placed in random order
(seed 20261130). The first 4 per sector that pass the data-eligibility test are used; a
company that fails is replaced by the next one in that sector's order. Eligibility never
depends on margin levels or on how margins changed.

**Data-eligibility test:** the company reports operating income and one of the revenue tags
in the fallback list, with a value (reported or derived) for every fiscal quarter ending from
2018-01-01 to the latest filing. Companies listed or created after 2018 therefore fail.

**Other rules:** one-off charges are not grounds for exclusion; verified ones are adjusted
and logged. The four development companies (Walmart, P&G, Home Depot, Apple) enter the
sample only if the draw selects them. Sectors are equally weighted (4 companies each), not
weighted by size.

**History of the draw:** earlier versions (10 candidates per sector, then all companies per
sector without the industry exclusion) were replaced before any SEC data was pulled for the
sample companies. The final draw is in `data/clean/sample_candidates.csv`, and the universe
snapshot is in `data/raw/sp500_constituents_<date>.csv`.

**Amendment:** the first eligibility run rejected several companies because of limits in my
extraction code, not missing data (revenue reported under tags not in my list, tags switched
between filings, restated figures mixed with originals). Four changes were made after seeing
which companies failed and before any margin of a sample company was examined: a wider revenue
tag list, stitching revenue tags by quarter, a coverage test tied to the analysis window
(continuous quarters from early 2018 through at least September 2023), and a no-missing-values
requirement. The first run's log is kept in `data/clean/eligibility_log_v1.csv`. As a result the
final sample differs from what the first run would have produced.

## Limitations
- Four companies cannot answer the question; findings are withheld until the full sample is built.
- Survivorship: only today's index members are in the universe, and companies listed after
  2018 fail the data-eligibility test.
- Airlines, casinos and gaming, and hotels, resorts and cruise lines (including online
  travel) are excluded, so results do not cover them. Other pandemic-affected firms that
  remain (for example live entertainment) are included.
- Index membership skews toward large companies.
- Walmart also recorded about $0.8B of restructuring charges in fiscal 2023 (Walmart
  International segment). This is below the screening threshold and is not adjusted.
- Breakeven inflation is a market-implied expectation and includes risk and liquidity
  premiums; it is not a forecast.
- Margins are associated with, not caused by, inflation; many other factors move margins.

## AI models used
- Claude (Anthropic): planning, code review, debugging and documentation drafting.
  Exact model/version: *Sonnet 5.5 Medium*

## To do
- [ ] Run the data-eligibility check and margin pipeline on the selected sample
- [ ] Final chart 2 and chart 3, with takeaway titles
- [ ] PDF with the three charts and a short description of each
- [ ] Final README check against the application instructions