-- Summerland farm operations: SQLite schema (DRAFT for review)
--
-- Needs SQLite 3.37+ (STRICT tables). SQLite ignores foreign keys unless every
-- connection runs:  PRAGMA foreign_keys = ON;
--
-- Conventions
--   Dates       TEXT, ISO 8601 (YYYY-MM-DD)
--   Money       INTEGER cents, so statement totals reconcile exactly
--   Unit prices REAL dollars per unit, as printed
--   Weight      REAL pounds, one decimal as printed on statements
--   Crop year   Nov 1 to Oct 31, named for the year it ends (CY2025 ends 2025-10-31)
--   Raw CSVs are never edited. Fixes go in data_correction with their evidence.
--
-- Not modeled yet: harvest log, labor log, bin receipts and notes. The repo has
-- no real rows for them to load or test against.

PRAGMA foreign_keys = ON;

-- ---------------------------------------------------------------------------
-- Provenance
-- ---------------------------------------------------------------------------

CREATE TABLE source_file (
    source_file_id  INTEGER PRIMARY KEY,
    path            TEXT NOT NULL UNIQUE,      -- relative to the repo root
    kind            TEXT NOT NULL CHECK (kind IN ('csv', 'pdf')),
    notes           TEXT
) STRICT;

-- One row per field changed between a raw file and this database.
CREATE TABLE data_correction (
    correction_id     INTEGER PRIMARY KEY,
    source_file_id    INTEGER NOT NULL REFERENCES source_file,
    source_row        INTEGER NOT NULL,        -- line in the file; the header is line 1
    field             TEXT NOT NULL,
    raw_value         TEXT,                    -- NULL when the raw cell was blank
    corrected_value   TEXT NOT NULL,
    evidence_file_id  INTEGER REFERENCES source_file,
    reason            TEXT NOT NULL,
    UNIQUE (source_file_id, source_row, field)
) STRICT;

-- ---------------------------------------------------------------------------
-- Blocks
-- ---------------------------------------------------------------------------

-- 2021-2024 statements cover the ranch as one unit; named blocks start in 2025.
-- 'ranch' rows hold that history so it is never credited to a single block.
CREATE TABLE block (
    block_id  INTEGER PRIMARY KEY,
    name      TEXT NOT NULL UNIQUE COLLATE NOCASE,
    level     TEXT NOT NULL CHECK (level IN ('ranch', 'block')),
    crop      TEXT NOT NULL,
    acres     REAL CHECK (acres > 0),          -- unknown today; needed for lbs/acre
    notes     TEXT
) STRICT;

-- Other spellings of the same block, e.g. 'Godornicez' for 'Codornices'.
CREATE TABLE block_alias (
    alias     TEXT PRIMARY KEY COLLATE NOCASE,
    block_id  INTEGER NOT NULL REFERENCES block
) STRICT;

-- Index Fresh renumbers blocks each season (Venados: 251532HA006, then
-- 261532HA012), so its ID identifies a block within a season, not a block.
CREATE TABLE block_season_code (
    index_block_id  TEXT PRIMARY KEY,
    block_id        INTEGER NOT NULL REFERENCES block,
    crop_year       INTEGER NOT NULL CHECK (crop_year BETWEEN 2000 AND 2100),
    UNIQUE (block_id, crop_year)
) STRICT;

-- ---------------------------------------------------------------------------
-- Grower statements (Index Fresh)
-- ---------------------------------------------------------------------------

-- One row per pool, period and block.
CREATE TABLE grower_statement (
    statement_id    INTEGER PRIMARY KEY,
    source_file_id  INTEGER NOT NULL REFERENCES source_file,
    source_row      INTEGER NOT NULL,
    block_id        INTEGER NOT NULL REFERENCES block,
    statement_date  TEXT CHECK (statement_date IS date(statement_date)),
    pool_label      TEXT NOT NULL,             -- '34A' and '34B' are separate statements
    variety         TEXT NOT NULL,
    period_start    TEXT NOT NULL CHECK (period_start IS date(period_start)),
    period_end      TEXT NOT NULL CHECK (period_end IS date(period_end)),
    crop_year       INTEGER NOT NULL GENERATED ALWAYS AS (
                        CAST(substr(period_start, 1, 4) AS INTEGER)
                        + (substr(period_start, 6, 2) >= '11')
                    ) STORED,
    bins_received   REAL NOT NULL CHECK (bins_received > 0),   -- field bins, ~960 lb each
    lbs_grade1      REAL CHECK (lbs_grade1 >= 0),
    lbs_grade2      REAL CHECK (lbs_grade2 >= 0),
    lbs_culls       REAL CHECK (lbs_culls >= 0),
    lbs_total       REAL NOT NULL CHECK (lbs_total > 0),
    gross_cents     INTEGER NOT NULL,
    charges_cents   INTEGER CHECK (charges_cents >= 0),        -- positive amount deducted
    refund_cents    INTEGER CHECK (refund_cents >= 0),         -- HAB export refund; NULL = not entered
    net_cents       INTEGER NOT NULL,
    notes           TEXT,
    CHECK (period_end >= period_start),
    UNIQUE (source_file_id, source_row),
    UNIQUE (block_id, period_start, pool_label)
) STRICT;

CREATE INDEX idx_statement_crop_year ON grower_statement (crop_year, block_id);

-- Receipt numbers are text: the sheet export dropped leading zeros (081390).
-- A receipt may appear on more than one statement.
CREATE TABLE statement_receipt (
    statement_id    INTEGER NOT NULL REFERENCES grower_statement ON DELETE CASCADE,
    receipt_number  TEXT NOT NULL CHECK (receipt_number GLOB '[0-9][0-9][0-9][0-9][0-9][0-9]'),
    PRIMARY KEY (statement_id, receipt_number)
) STRICT, WITHOUT ROWID;

-- Season totals from annual PDFs. 2023 exists both here and as statements, so
-- never add the two tables together; use v_crop_year.
CREATE TABLE season_total (
    crop_year       INTEGER PRIMARY KEY,
    source_file_id  INTEGER NOT NULL REFERENCES source_file,
    grower_name     TEXT NOT NULL,             -- 2021 was billed to Big Seed Farms
    bins_received   REAL NOT NULL CHECK (bins_received > 0),
    lbs_total       REAL NOT NULL CHECK (lbs_total > 0),
    gross_cents     INTEGER,
    net_cents       INTEGER
) STRICT;

-- ---------------------------------------------------------------------------
-- Exotic fruit sales
-- ---------------------------------------------------------------------------

-- NOCASE merges 'cecilio' and 'Cecilio'. Similar but different names, such as
-- 'Cesar' and 'Cesillo', stay separate unless the farm confirms a match.
CREATE TABLE buyer (
    buyer_id  INTEGER PRIMARY KEY,
    name      TEXT NOT NULL UNIQUE COLLATE NOCASE
) STRICT;

CREATE TABLE exotic_sale (
    sale_id         INTEGER PRIMARY KEY,
    source_file_id  INTEGER NOT NULL REFERENCES source_file,
    source_row      INTEGER NOT NULL,
    sale_date       TEXT NOT NULL CHECK (sale_date IS date(sale_date)),
    buyer_id        INTEGER REFERENCES buyer,  -- NULL when no buyer was recorded
    product         TEXT NOT NULL,             -- cleaned group, e.g. 'Passionfruit'
    fruit_raw       TEXT NOT NULL,             -- as typed, e.g. 'Red'
    quantity        REAL NOT NULL,
    unit            TEXT NOT NULL CHECK (unit IN ('lb', 'box', 'unknown')),
    unit_price      REAL,
    revenue_cents   INTEGER NOT NULL,
    UNIQUE (source_file_id, source_row)
) STRICT;

CREATE INDEX idx_exotic_sale_product ON exotic_sale (product, sale_date);

-- ---------------------------------------------------------------------------
-- Market prices (Index Fresh "Fresh Facts")
-- ---------------------------------------------------------------------------

CREATE TABLE market_price (
    report_date     TEXT NOT NULL CHECK (report_date IS date(report_date)),
    fruit_size      INTEGER NOT NULL CHECK (fruit_size > 0),
    variety         TEXT NOT NULL CHECK (variety IN ('Hass', 'Organic Hass')),
    price_low       REAL NOT NULL CHECK (price_low > 0),       -- dollars per lb
    price_high      REAL NOT NULL,
    price_mid       REAL GENERATED ALWAYS AS ((price_low + price_high) / 2) VIRTUAL,
    source_file_id  INTEGER NOT NULL REFERENCES source_file,
    PRIMARY KEY (report_date, fruit_size, variety),
    CHECK (price_high >= price_low)
) STRICT, WITHOUT ROWID;

-- ---------------------------------------------------------------------------
-- Views
-- ---------------------------------------------------------------------------

-- Returns by block and crop year. Filter level = 'block' to compare blocks.
CREATE VIEW v_block_year AS
SELECT s.crop_year,
       b.name                                        AS block,
       b.level,
       SUM(s.bins_received)                          AS bins,
       ROUND(SUM(s.lbs_total), 1)                    AS lbs_total,
       SUM(s.net_cents) / 100.0                      AS net_dollars,
       SUM(s.net_cents) / 100.0 / SUM(s.lbs_total)   AS net_per_lb
FROM grower_statement AS s
JOIN block AS b USING (block_id)
GROUP BY s.crop_year, s.block_id;

-- One row per crop year: the annual PDF when there is one, else the statements.
CREATE VIEW v_crop_year AS
SELECT crop_year, 'annual_pdf' AS basis, bins_received AS bins, lbs_total,
       net_cents / 100.0 AS net_dollars
FROM season_total
UNION ALL
SELECT crop_year, 'statements', SUM(bins_received), ROUND(SUM(lbs_total), 1),
       SUM(net_cents) / 100.0
FROM grower_statement
WHERE crop_year NOT IN (SELECT crop_year FROM season_total)
GROUP BY crop_year;

-- Statements that do not add up. These are a view, not CHECK constraints, so an
-- unresolved row can still load and stay visible. An empty result does not prove
-- the data is right: a wrong net and wrong charges can still balance.
CREATE VIEW v_statement_issue AS
SELECT statement_id, source_row, 'grades do not sum to lbs_total' AS issue,
       ROUND(COALESCE(lbs_grade1, 0) + COALESCE(lbs_grade2, 0)
             + COALESCE(lbs_culls, 0) - lbs_total, 1) AS difference
FROM grower_statement
WHERE ABS(COALESCE(lbs_grade1, 0) + COALESCE(lbs_grade2, 0)
          + COALESCE(lbs_culls, 0) - lbs_total) > 1.5
UNION ALL
SELECT statement_id, source_row, 'gross - charges + refund does not equal net (dollars)',
       (gross_cents - COALESCE(charges_cents, 0) + COALESCE(refund_cents, 0) - net_cents) / 100.0
FROM grower_statement
WHERE ABS(gross_cents - COALESCE(charges_cents, 0) + COALESCE(refund_cents, 0) - net_cents) > 2
UNION ALL
SELECT statement_id, source_row, 'statement_date is not after period_end',
       julianday(statement_date) - julianday(period_end)
FROM grower_statement
WHERE statement_date <= period_end;
