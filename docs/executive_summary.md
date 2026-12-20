# Executive Summary — Mobilité Montréal Data Platform

**Prepared for:** Director of Mobility, City of Montréal  
**Prepared by:** Studio Mobilité (Data Engineering — Sprint 2)  
**Data sources:** BIXI Montréal open trip data (CC BY 4.0) & Open-Meteo historical weather archive (CC BY 4.0)

---

## 1. What the platform delivers every month

Each month, an automated, idempotent batch pipeline ingests BIXI trip extracts and Montréal hourly weather, validates them, and publishes four analytics-ready relational tables (PostgreSQL) plus operational audit tables:

- **`gold.daily_rides`** — Daily trip volume, mean/median trip duration, member share (where available), weekday/weekend flag, and daily Montréal temperature & precipitation.
- **`gold.hourly_profile`** — Season-level hourly departure share (0–23h) to track commuter peaks vs. leisure demand.
- **`gold.station_day`** — Daily departures and arrivals per station to support rebalancing and infrastructure planning.
- **`gold.weather_daily`** — Cleaned daily weather aggregates (temperature, rain, snow, wind, observed hours).

Every run is reproducible and safe to re-execute: raw files are fingerprinted (SHA-256) in bronze storage, silver Parquet partitions are partitioned by `season/month`, and gold tables use delete-insert by partition so re-runs never double-count rides.

## 2. What the platform watches automatically

Rather than relying on manual CSV checks, the platform enforces automated contracts and drift monitoring:

- **Schema drift protection:** Every incoming BIXI file is checked against a registry of known eras (`era_a` 2014–2020, `era_b` 2021, `era_c` 2022+). An unrecognized header immediately halts the run (`exit 1`) and alerts engineering before corrupted data reaches dashboards.
- **Data-quality gates & cleaning log:** Impossible timestamps, out-of-range durations (< 1 min or > 2 h), swapped latitude/longitude, out-of-Montréal coordinates, missing end stations, and duplicates are explicitly repaired or dropped, with exact row counts recorded in `ops.dq_results`. Hard range violations stop the run; share thresholds (e.g., > 2% undocked rides, > 5% duplicates) raise analyst warnings.
- **Season-over-season drift (`ops.drift_report`):** Tracks KPI continuity breaks (such as `is_member` disappearing in 2022) and distribution shifts (PSI & KS tests on duration, hour of day, station mix, weekday share, and daily volume) so engineers and analysts know whether a change is a data-format issue or real rider behavior.

## 3. What the platform cannot yet answer — and data to request from BIXI

Because of gaps in the public BIXI schema (especially after the 2022 format change), the current marts **cannot** answer:
- Member vs. casual ridership trends after 2021 (`member_share` is intentionally `NULL`, never `0`).
- Continuous station-level history across the 2022 break (station IDs disappeared; 2022+ uses station names only).
- E-bike vs. classic bike adoption, station dock saturation, or repeat-rider frequency.

**Recommended data requests to BIXI Montréal:**
1. **Native, stable `ride_id`** — enables exact deduplication and safe handling of upstream corrections.
2. **Persistent `station_id` in 2022+ exports** (with a station history table for renames/relocations) — restores multi-year station analytics.
3. **Bike type (`classic` / `ebike`) and aggregated member/casual flag** — unlocks fleet-planning and modal-shift KPIs without introducing personal data.
4. **Daily dock capacity per station** — enables saturation and rebalancing analysis.
5. **Advance schema-change notice (data contract)** — prevents unexpected monthly pipeline stops.
