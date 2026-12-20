# Sprint 2 · Data Engineer — Mobilité Montréal: the BIXI + weather pipeline

**420-977-VA · AI Development Project · LEA.EU Data Science & AI · Vanier College** · Instructor: Steve Ataky, Ph.D.

Studio Mobilité is building the City of Montréal's mobility data platform. First sources: **BIXI open trip data**
(one file per season since 2014, in **three incompatible formats**) and **hourly weather** from the Open-Meteo
archive API. You build the monthly pipeline — bronze (files + MongoDB) → silver (uniform parquet, validated) →
gold (PostgreSQL marts) — idempotent, gated, drift-aware, scheduled on GCP with and without Docker.

Read `docs/Sprint2_Brief_Mobilite_Montreal.docx` first: problem, requirements per layer, deliverables, rubric.

## Package contents

```
sprint2/
├── README.md · requirements.txt · .env.example · Dockerfile · .dockerignore
├── src/
│   ├── config.py            paths, env, constants (timezone, silver schema)
│   ├── storage.py           MongoDB (Atlas) or JSONL fallback · Neon PostgreSQL or SQLite fallback
│   ├── schema_registry.py   era detection (era_a / era_b / era_c), adapters → uniform schema, SchemaDriftError
│   ├── bronze.py            file manifest (sha256), Open-Meteo fetch, weather_raw, run log
│   ├── silver.py            cleaning rules with counts, pandera gates, parquet partitions, weather tidy-up
│   ├── gold.py              marts (daily_rides, hourly_profile, station_day, weather_daily, ops.*) — delete-insert loads
│   ├── drift.py             schema drift · KPI continuity · PSI/KS distribution drift → ops.drift_report
│   ├── run_pipeline.py      the CLI the scheduler calls (exit 0 ok / 1 stopped)
│   ├── download_bixi.py     real data: discovers the season zips on bixi.com and downloads them
│   └── make_sample_data.py  INSTRUCTOR: seeded replica of the three formats + weather JSON + planted defects
├── sql/schema.sql           gold + ops DDL for Neon
├── tests/                   pytest (registry, cleaning rules, PSI, e2e on sample); ground_truth/ INSTRUCTOR ONLY
├── notebooks/
│   ├── 00_student_template.ipynb
│   └── 01_solution_pipeline_walkthrough.ipynb   INSTRUCTOR ONLY — executed end to end on the sample
├── docs/
│   ├── Sprint2_Brief_Mobilite_Montreal.docx · architecture.svg · deploy_guide.md
└── tools/                   build scripts for notebooks and brief (instructor)
```

## Quick start (from a fresh clone)

```bash
git clone https://github.com/rahimeblc/rahime_nacak_sprint_2_data_engineering.git
cd rahime_nacak_sprint_2_data_engineering
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env            # fill MONGODB_URI (Atlas) and DATABASE_URL (Neon); leave empty for local fallback

# Option 1: Real BIXI data (3 seasons spanning the 2022 schema break)
python -m src.download_bixi --seasons 2021 2023 2024
python -m src.run_pipeline --season 2021
python -m src.run_pipeline --season 2023 --drift 2021 2023
python -m src.run_pipeline --season 2024 --drift 2023 2024

# Option 2: Single month run (what the monthly scheduler executes)
python -m src.run_pipeline --season 2024 --month 6

# Tests & walkthrough notebook
pytest -q
jupyter lab notebooks/pipeline_walkthrough.ipynb
```

Without `.env` credentials, the pipeline uses `data/bronze/_mongo_fallback/*.jsonl` and `data/gold.db` (SQLite) — same code, same tables. With MongoDB Atlas + Neon PostgreSQL it writes directly to the cloud stores. Initialize the Postgres schemas once with:

```bash
psql "$DATABASE_URL" -f sql/schema.sql
```

## Documentation & Deliverables

- **Walkthrough notebook (executed with outputs):** `notebooks/pipeline_walkthrough.ipynb`
- **Architecture & 5 design decisions:** `docs/architecture.svg` · `docs/design_decisions.md`
- **Limitations & negative results:** `docs/LIMITATIONS.md`
- **One-page executive summary:** `docs/executive_summary.md`
- **GCP deployments (VM + cron & Cloud Run Job + Scheduler):** `deploy/path_a_vm.sh`, `deploy/crontab.txt`, `deploy/path_b_cloudrun.sh`, and comparison table in `docs/deploy_evidence/README.md`.
  - *Cloud Run ephemeral disk strategy:* The container downloads the target season's raw zip at runtime (`src/download_bixi.py`) or mirrors from `GCS_BUCKET`, keeping the image lean and secrets/data completely outside the container image.

## Privacy & Law 25 Compliance

- **Personal data in this platform:** **None.** BIXI Montréal open trip data contains only station names/codes, coordinates, timestamps, duration, and (pre-2022) an anonymous member/casual flag. Open-Meteo weather data contains only meteorological measurements. No names, emails, payment tokens, or user identifiers are collected or stored.
- **What would change if rides carried a `user_id`:**
  1. **Legal basis & PIA:** Conduct a Law 25 Privacy Impact Assessment (EFVP) before ingesting personal identifiers and document retention limits.
  2. **De-identification at ingestion (Bronze → Silver):** Never expose raw `user_id` in Silver or Gold. Either drop `user_id` completely if not needed by marts, or replace it with a keyed HMAC-SHA256 pseudonym whose secret key lives in Secret Manager and is rotated/isolated from analytics roles.
  3. **Access control & encryption:** Restrict Bronze storage (GCS/MongoDB) to a locked-down ETL service account; enforce least-privilege read-only roles on Gold; ensure `user_id` never appears in `pipeline_runs`, `dq_results`, or application logs.
  4. **Deletion / anonymization:** Support subject-access and deletion workflows by isolating any mapping table outside the analytical warehouse.

## Contribution Table

| Member | Responsibilities |
|---|---|
| Rahime Nacak | Bronze ingestion, schema registry & bugfixes, silver cleaning/gates, gold marts, drift analysis, notebook, docs & GCP deployment |

## Data Licences & Citations

- **BIXI Montréal open trip data** — CC BY 4.0, via the Ville de Montréal open-data portal (`https://bixi.com/en/open-data/`).
- **Open-Meteo Historical Weather API** — CC BY 4.0 (`https://open-meteo.com/`).
- Neither dataset contains personal data.
