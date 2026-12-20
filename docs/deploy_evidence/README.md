# Deployment Evidence — GCP Path A vs. Path B

Deployment scripts and scheduler configs are in `deploy/`:
- **Path A (Compute Engine VM + cron, no Docker):** [`deploy/path_a_vm.sh`](../../deploy/path_a_vm.sh), [`deploy/crontab.txt`](../../deploy/crontab.txt)
- **Path B (Cloud Run Job + Cloud Scheduler, Docker):** [`Dockerfile`](../../Dockerfile), [`deploy/path_b_cloudrun.sh`](../../deploy/path_b_cloudrun.sh)

## Comparison Table (Path A vs. Path B)

| Criterion | Path A (Compute Engine VM + cron) | Path B (Cloud Run Job + Cloud Scheduler) |
|---|---|---|
| **Steps done by hand** | Provision VM, SSH in, install `python3-venv` & `git`, clone repo, create venv, `pip install`, write `.env` (`chmod 600`), pull raw data, configure `crontab -e`, set VM timezone. | Enable GCP APIs, store secrets in Secret Manager, run `gcloud run jobs deploy --source .`, create Cloud Scheduler HTTP job. |
| **Time to redeploy after a code change** | ~1–2 min: SSH into VM, `git pull`, reinstall requirements if changed. | ~3–5 min: `gcloud run jobs deploy --source .` (Cloud Build rebuilds image and updates job revision). |
| **What runs when nothing is scheduled (and what it costs)** | The `e2-medium` VM runs 24/7 even though the batch job runs ~15–30 min/month (~US\$25–30/month plus 30 GB disk). | Nothing runs; scales to zero between monthly runs. Pay only for container execution seconds + negligible Artifact Registry / Secret Manager / Scheduler storage (~US\$0–2/month). |
| **Where the secrets live** | Plaintext `.env` file on the VM disk (`chmod 600`), outside git. | Google Cloud Secret Manager (`mobilite-mongo`, `mobilite-pg`), injected as env vars at runtime — never in the image or repo. |
| **How you know a run failed** | Must SSH in and inspect `data/logs/cron.log` or configure external log forwarding / mail alerts; `ops.pipeline_runs` records `"failed"`. | Exit code 1 marks the Cloud Run Job execution as `FAILED` in Cloud Logging & Cloud Monitoring; native alerting policy on `run.googleapis.com/job/completed_execution_count` (`result=failed`). |
| **What breaks if Python or a library is upgraded on the host** | OS security/Python upgrades on the VM can break the venv or native wheels (`psycopg`, `pyarrow`). | Nothing — the container image pins `python:3.12-slim` and `requirements.txt`; runtime is immutable and identical to local Docker builds. |

## Bronze Files Strategy in Path B (Ephemeral Disk)

Cloud Run Jobs have an ephemeral filesystem. In `deploy/path_b_cloudrun.sh`, the container fetches the target season's raw files at runtime (`python -m src.download_bixi --seasons YYYY`) before invoking `src.run_pipeline` (or mirrors from `GCS_BUCKET` if set). This keeps the Docker image small (< 500 MB) and ensures raw data and secrets are never baked into the container image.

## Capturing Logs (Run Checklist)

When deploying on your GCP project, save the following logs into this folder (with any connection strings redacted):
- `path_a_ok.log` — VM cron / CLI run exiting with `exit=0` + idempotency re-run showing identical row counts.
- `path_a_failed.log` — Gated failure (`SchemaDriftError` or `QualityGateError`) exiting with `exit=1`.
- `path_b_ok.log` — `gcloud logging read` output for a successful Cloud Run Job execution + idempotency re-run.
- `path_b_failed.log` — `gcloud logging read` output for a failed Cloud Run Job execution (`exit=1`).
