# Inflation and profit margins: who held up?

**Question:** When US inflation surged between April 2021 and May 2023, which
companies kept their operating margins and which lost them?

This project combines macro data from FRED with company-level data from SEC
filings (XBRL company facts), cleaned and charted entirely in R.

## Data sources
- **FRED** (St. Louis Fed): `T10YIE` (10-year breakeven inflation rate) and
  `CPIAUCSL` (CPI, all urban consumers), pulled with the `fredr` package.
- **SEC EDGAR** company facts API: revenue and operating income by quarter.

## How to run
1. Get a free FRED API key and add `FRED_API_KEY=...` to your `.Renviron`.
2. Add `SEC_USER_AGENT="Your Name you@email.com"` to your `.Renviron`
   (the SEC requires requests to identify themselves).
3. Run the scripts in `R/` in numeric order.

## Data notes
- **Surge window:** the contiguous run of months with CPI year-over-year above 4%.
- **Missing CPI:** October 2025 was not published by BLS (federal shutdown), so
  year-over-year inflation is blank for October 2025 and October 2026.
- **Revenue tags:** companies report revenue under different XBRL tags; the
  pipeline uses the first tag in a fallback list that is still current.
- **Q4 values:** companies file no standalone Q4, so it is derived as the full
  year minus Q1 to Q3 (a reported Q4 is used when available).
- **Fiscal calendars** differ by company and are not aligned to calendar quarters.

## AI models used
(List the models and what you used them for.)

*Work in progress.*