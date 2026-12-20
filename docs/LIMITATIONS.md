# LIMITATIONS — what the marts cannot say, and why

## 1. Data limitations (from the source)
- **No member flag after 2021.** `gold.daily_rides.member_share` is NULL for 2022+ (era_c has no `is_member`). Any member vs casual trend stops in 2021.
- **No station id after 2022.** era_c identifies stations by name only. Station keys change from `code:<id>` to `name:<normalised name>`, so `gold.station_day` cannot be joined across the 2022 break. The drift report's station-mix PSI across 2021→2023 is therefore *structural*, not behavioural.
- **Name normalisation is not perfect.** Accent/case variants are merged (`norm_name`), but renamed stations, moved docks, and temporary stations stay separate keys.
- **No native ride id.** `ride_id` is a hash of (start_ts, end_ts, start key, end key). Two real rides with identical values collapse into one (rare but possible at busy docks with second-level timestamps); a corrected re-export that shifts a timestamp creates a "new" ride.
- **No bike type / e-bike flag, no dock capacity, no user id.** We cannot measure e-bike adoption, station saturation, or repeat use.
- **Duration in era_c is derived** (end − start), not published; era_a/b duration is the published value. Small definitional differences may exist.
- **BIXI already filters rides < 1 min and > 2 h** in its open data; our gate repeats it, so we cannot study very short/long rides.
- **Weather is one point** (Montréal centre, Open-Meteo reanalysis), not per station, and is modelled, not observed.

## 2. Pipeline limitations (our choices)
- **Memory-bound gold load:** `read_silver_rides` loads all parquet for the selected seasons into pandas. Fine for 3 seasons on a laptop (~10–12 M rows/season) but would need DuckDB/Spark or per-month aggregation for the full 2014–2026 history.
- **Cross-file duplicates** are removed at read time (silver → gold), not in the parquet itself; silver can contain the same ride in two source partitions.
- **Hourly profile mart** is replaced per season, not per month; a single-month run recomputes the season profile from whatever months are in silver.
- **JSONL fallback** for Mongo rewrites the file on every insert — only for local development.
- **Drift thresholds** (PSI 0.10 / 0.25; KS p < 0.01) are industry conventions, not calibrated on BIXI. With n = 200 000, KS flags almost everything; PSI carries the decision.
- **Deployments** were configured following `deploy_guide.md`; evidence for each path is in `docs/deploy_evidence/` (see status there).

## 3. Negative results (honesty)
- The provided `download_bixi.py` matched the year anywhere in the URL (`/uploads/2023/06/Historique-BIXI-2014.zip` → 2023), so it downloaded wrong seasons. Fixed to match the file name only.
- `run_pipeline.rides_files()` filtered by year in the *file* name; 2023/2024 CSVs don't carry it (`DonneesOuvertes.csv`). Fixed to match on the path (season folder).
- `gold.load_gold()` did not JSON-serialize the `members` list column written by `download_bixi.py` into `file_manifest`, causing SQLite/SQL insertion to fail on `ops.schema_registry`. Fixed to serialize list/dict columns and aligned `sql/schema.sql`.
- Real 2023 BIXI data contains rows with null `STARTSTATIONNAME`, which triggered Pandera's non-nullable `start_station_key` hard gate on the first run. Added `missing_start_station_dropped` to `_clean()` in `src/silver.py` so these rows are explicitly counted and dropped.
- `sprint2_sample_data.zip` and `make_sample_data.py` were not distributed, so the planted-defect sample could not be run; the pipeline was validated on **real data** (2021, 2023, 2024) and on the unit tests' synthetic defects instead. The planted-defect list in the brief is mapped to the cleaning rule that handles each one in the notebook.

## 4. Data to request from BIXI / the City
1. A **native, stable ride id** (exact dedup, corrections).
2. **Station ids in the 2022+ files** plus a station reference table with history (moves, renames).
3. **Bike type** (classic / e-bike) and **member vs casual** flag restored (aggregated if needed for privacy).
4. **Dock capacity** per station per day (saturation, rebalancing).
5. A **published schema and change log** (data contract) so format changes are announced, not discovered.

## 5. Next to monitor
- Weekly PSI on duration / hour / weekday vs the same weeks last season.
- Share of rides with no end station and share of unknown station names (new stations).
- Row-count continuity per month (an outage gap shows as a drop in `gold.daily_rides`).
