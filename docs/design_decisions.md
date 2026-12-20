# Architecture & design decisions — Sprint 2

Diagram: [architecture.svg](architecture.svg) (sources → bronze → silver → gold → consumers, with the stores,
the scheduler and monitoring).

```mermaid
flowchart LR
  subgraph Sources
    B["BIXI open data<br/>zip per season, 3 formats"]
    W["Open-Meteo archive API<br/>hourly JSON"]
  end
  subgraph Bronze
    F["Raw files byte-for-byte<br/>data/bronze or GCS"]
    M[("MongoDB Atlas<br/>file_manifest · weather_raw<br/>pipeline_runs · dq_results · drift_reports")]
  end
  subgraph Silver
    R["Schema registry<br/>era_a / era_b / era_c adapters"]
    P["Parquet<br/>season=YYYY/month=MM<br/>pandera gates + cleaning log"]
  end
  subgraph Gold
    G[("Neon PostgreSQL<br/>gold.daily_rides · hourly_profile<br/>station_day · weather_daily<br/>ops.schema_registry · dq_results · drift_report")]
  end
  C["Consumers<br/>analysts · BI · next sprint ML"]
  S["Cloud Scheduler → Cloud Run Job<br/>or VM cron"] -.triggers.-> R
  B --> F --> R
  W --> M --> P
  F -. sha256 .-> M
  R --> P --> G --> C
  G -. exit code / run log .-> MON["Monitoring<br/>Cloud Logging alert on failed execution"]
```

## Five design decisions (with the rejected alternative)

| # | Decision | Rejected alternative | Why |
|---|---|---|---|
| 1 | **Rides go to parquet (silver) and PostgreSQL marts (gold); MongoDB holds only manifests, raw API JSON, run logs, DQ results and drift reports.** | Store every ride as a Mongo document. | ~10 M rides/season are flat, uniform, and queried by aggregation; a columnar file + relational marts is 10–50× smaller and faster, and Atlas M0 is 512 MB. Mongo is the right store for what is *semi-structured and variable* (API payloads, logs). |
| 2 | **Unknown header ⇒ `SchemaDriftError`, the run stops (exit 1).** | Skip the file with a warning, or guess a mapping by column similarity. | A skipped file silently removes a month from the marts; a guessed mapping can swap start/end or units. Stopping is loud, cheap to fix (register a new era) and never corrupts gold. |
| 3 | **Delete-insert by partition (season/month) for every gold load; deterministic `ride_id` = md5(start_ts, end_ts, start key, end key).** | Append-only, or row-level upsert on a surrogate id. | Append doubles counts on re-run. Upsert needs a stable natural key that BIXI does not publish and is slow row by row. Replacing a whole partition is simple, atomic and makes re-runs no-ops. |
| 4 | **Hard gates vs soft gates.** Range checks (duration 60–7200 s, coordinates inside Montréal, valid season/month, tz-aware timestamps) are pandera hard gates that stop the run *after* the cleaning rules; share thresholds (missing end station > 2 %, duplicates > 5 %) are warnings logged in `dq_results`. | Make everything a hard gate, or make everything a warning. | A value outside physical range after cleaning means the code or the source is broken → stop. A share drifting up is a signal for an analyst, not a reason to withhold a whole month of otherwise good data. |
| 5 | **Keep era-specific gaps as NULL, never impute: `is_member` is NULL for 2022+, so `member_share` is NULL, not 0.** Station key is `code:<id>` before 2022 and `name:<normalised name>` after. | Fill `is_member` with 0 / the 2021 mean; build a fuzzy name→code crosswalk. | A 0 would read as "no members rode" — a false fact. A fuzzy crosswalk would silently mis-assign stations; we document the break in drift (KPI continuity) and LIMITATIONS instead and request station ids from BIXI. |

Additional choices:
- **Timezone:** all timestamps tz-aware `America/Toronto`; era_c epoch-ms is UTC → converted. Weather DST fall-back hour is ambiguous → set NaT and dropped, then reindexed so gaps are explicit NULL rows.
- **Scheduling:** both paths call the same CLI (`python -m src.run_pipeline --season YYYY --month MM`); the exit code is the contract with the scheduler.
- **Secrets:** `.env` locally (git- and docker-ignored), Secret Manager for Cloud Run, a root-only `.env` on the VM.
