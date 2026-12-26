# CLAUDE.md

Operations data pipeline for a real ~80-acre avocado, citrus and passionfruit ranch in Summerland, CA. Google Forms and Apps Script feed a master Google Sheet and owner dashboard. This repo holds that code, data exports, and a Python yield model. See `README.md` for the layout.

## Current work

Adding a SQLite database built from the CSVs in this repo. `database/schema.sql` is a draft. The loader, queries, tests and CI do not exist yet.

## Data rules

- **Never edit raw data** in `data/`. Record each fix in `data_correction` with the raw value, new value and the PDF that proves it. If there is no proof, leave the value alone and report it.
- **The PDF statement wins** over the sheet export when they disagree. Some PDFs are scans with no text layer, so read the page image. Text layers from OCR contain errors too.
- **Totals that balance can still be wrong.** Compare with the PDF before calling a row verified.
- **Crop year** is Nov 1 to Oct 31, named for the year it ends. Exotic sales are reported by calendar year.
- **`bins_received` means field bins** (about 960 lb), not 40 lb packing units.
- **Block IDs from Index Fresh change every season.** Join on `block`, never on `index_block_id` across years.
- **2021-2024 is ranch-level data.** Do not assign it to named blocks.
- **Do not add `season_total` to `grower_statement`.** 2023 is in both. Use `v_crop_year`.
- **Receipt numbers are six-character text.** Restore leading zeros the sheet dropped.
- **Do not guess that two names match.** Ask before merging buyers or blocks that differ by more than capitalization.
- CY2026 is a partial season. Say so wherever it is compared with other years.

## Known problems in `grower_statements_sheet_export.csv`

Line numbers count the header as line 1. Not every row has been compared with its PDF.

| Line | Statement | Problem | PDF shows |
|---|---|---|---|
| 9, 10, 27 | 2024 pools 30 and 31; 2025 pool 37, La Casa | net is 0.35 to 0.69 higher than gross minus charges | not checked; probably an export refund |
| 11 | 2024 pool 34A | charges and receipt blank | charges 3,394.62; receipt 053526 |
| 12 | 2024 pool 34B | gross 2,040.19; charges blank | gross 22,040.19; read the charges from the PDF |
| 23 | 2025 pool 35, El Puma | net 21,710.92 (leaves out a 2.30 refund) | 21,713.22 |
| 24 | 2025 pool 35, Las Abejas | total 20,250.1 lb; refund not recorded | 20,670.0; refund 6.07 |
| 25 | 2025 pool 35, Venados | grade 1 9,350.5 lb; refund not recorded | 32,060.5; refund 15.10 |
| 33-36 | 2026 pool 31 | statement date is the period start | no date printed on the page checked (line 33) |
| 45 | 2026 pool 34, La Casa | grade 2 23.7 lb | 70.6 |
| 48 | 2026 pool 35, Caballos | culls blank; grades 104.2 lb short | no PDF in the repo |
| 48-50 | 2026 pool 35 | statement date is the period end | no PDF in the repo |

In `exotic_sales_historical.csv` every unit is `lb`, but the 2023-2025 source sheets record some lemons by the box. Treat lemon quantities and $/lb as unreliable until the units are sorted out.

## Commands

Run from the repo root.

```bash
# Parser checks (sample text; no extra packages needed)
python3 pipeline/grower_statement_scanner/test_parse_jul09.py

# Parser checks against real 2024 PDFs (needs: pip install pymupdf)
python3 pipeline/grower_statement_scanner/test_parse_2024_pools.py

# Rebuild derived CSVs; with unchanged inputs, git diff should be empty
python3 pipeline/master_sheet/import_passionfruit_history.py
python3 dashboard_example/build_dashboard_example.py

# Check that the schema loads, without creating a database file
python3 -c "import sqlite3; sqlite3.connect(':memory:').executescript(open('database/schema.sql').read()); print('schema ok')"
```

The parser tests exercise Python copies of the logic in `Code.gs`, not `Code.gs` itself. Change both together, and do not claim the Apps Script is tested.

The yield model (`pipeline/yield_prediction/`) has its own README. Running it calls the Open-Meteo API and overwrites `outputs/`, so ask first.

## Yield model limits

It trains on 15 seasons with 25 features. The CY2025 holdout error is 14%, but cross-validation error averages 29%. Report both. Never use CY2025 to fit or tune.

## Definition of done

A change is done when:

1. The commands above that apply to it pass, and the output was read.
2. Database changes load from an empty database, twice in a row, with the same result.
3. Loaded row counts and yearly totals match the source files, apart from logged corrections.
4. `v_statement_issue` lists only rows that are explained in this file.
5. New logic has a test that fails without it.
6. `git diff` contains only what the task needed.

## Working in this repo

- Work on a branch and open a pull request. Do not commit to `main` directly.
- Ask before pushing, adding a dependency, or changing `schema.sql` after data loads against it.
- The repo is public with the farm owner's permission. That covers the data already here. Ask before adding new personal, financial or worker data.
- Never commit API keys, Google Sheet IDs, `.env` files or database files. `NASS_API_KEY` comes from the environment.
- Say plainly what was not checked.
