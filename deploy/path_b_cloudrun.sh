#!/usr/bin/env bash
# Path B — Docker → Cloud Run Job + Cloud Scheduler, secrets in Secret Manager.
# Usage: export MONGODB_URI=... DATABASE_URL=... ; PROJECT=my-gcp-project ./deploy/path_b_cloudrun.sh
set -euo pipefail
: "${PROJECT:?set PROJECT}"; : "${MONGODB_URI:?export MONGODB_URI}"; : "${DATABASE_URL:?export DATABASE_URL}"
REGION=northamerica-northeast1
gcloud config set project "$PROJECT"
PNUM=$(gcloud projects describe "$PROJECT" --format='value(projectNumber)')
SA="$PNUM-compute@developer.gserviceaccount.com"

gcloud services enable run.googleapis.com artifactregistry.googleapis.com cloudbuild.googleapis.com \
  cloudscheduler.googleapis.com secretmanager.googleapis.com

# secrets (created once; re-running adds a new version)
for pair in "mobilite-mongo:$MONGODB_URI" "mobilite-pg:$DATABASE_URL"; do
  name=${pair%%:*}; val=${pair#*:}
  gcloud secrets describe "$name" >/dev/null 2>&1 || gcloud secrets create "$name" --replication-policy=automatic
  printf '%s' "$val" | gcloud secrets versions add "$name" --data-file=-
  gcloud secrets add-iam-policy-binding "$name" --member="serviceAccount:$SA" --role=roles/secretmanager.secretAccessor >/dev/null
done

# The container downloads the season itself at run time (ephemeral disk), then runs the month.
gcloud run jobs deploy mobilite-etl --source . --region $REGION \
  --set-secrets MONGODB_URI=mobilite-mongo:latest,DATABASE_URL=mobilite-pg:latest \
  --command=sh --args="-c,python -m src.download_bixi --seasons 2024 && python -m src.run_pipeline --season 2024 --month 6" \
  --task-timeout=60m --memory=8Gi --cpu=2 --max-retries=0

gcloud run jobs execute mobilite-etl --region $REGION --wait          # ok run
gcloud run jobs execute mobilite-etl --region $REGION --wait          # idempotency (same counts)

gcloud scheduler jobs create http mobilite-etl-monthly --location $REGION \
  --schedule="15 6 1 * *" --time-zone="America/Toronto" \
  --uri="https://$REGION-run.googleapis.com/apis/run.googleapis.com/v1/namespaces/$PROJECT/jobs/mobilite-etl:run" \
  --http-method POST --oauth-service-account-email "$SA"

echo "Gated failure demo: gcloud run jobs execute mobilite-etl --region $REGION --wait --args='-c,python -m src.run_pipeline --season 1999'"
echo "Logs: gcloud logging read 'resource.type=cloud_run_job AND resource.labels.job_name=mobilite-etl' --limit 50"
