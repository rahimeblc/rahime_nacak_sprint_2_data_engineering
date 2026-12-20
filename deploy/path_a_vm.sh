#!/usr/bin/env bash
# Path A — Compute Engine VM + cron (no Docker). Run from your laptop with gcloud authenticated.
# Usage: PROJECT=my-gcp-project REPO=https://github.com/rahimeblc/rahime_nacak_sprint_2_data_engineering.git ./deploy/path_a_vm.sh
set -euo pipefail
: "${PROJECT:?set PROJECT}"; : "${REPO:?set REPO}"
ZONE=northamerica-northeast1-a
gcloud config set project "$PROJECT"
gcloud compute instances create mobilite-etl --machine-type=e2-medium --zone=$ZONE \
  --image-family=debian-12 --image-project=debian-cloud --boot-disk-size=30GB --scopes=storage-ro

# Everything below runs on the VM. The .env is created interactively so the secrets never touch this script.
gcloud compute ssh mobilite-etl --zone=$ZONE --command "
  sudo apt-get update && sudo apt-get install -y python3-venv git &&
  git clone $REPO mobilite && cd mobilite &&
  python3 -m venv .venv && .venv/bin/pip install -q -r requirements.txt &&
  cp .env.example .env && chmod 600 .env && echo 'Now edit ~/mobilite/.env (MONGODB_URI, DATABASE_URL)'"

cat <<'EOF'
Next, on the VM (gcloud compute ssh mobilite-etl --zone=northamerica-northeast1-a):
  nano ~/mobilite/.env
  cd ~/mobilite && .venv/bin/python -m src.download_bixi --seasons 2024
  .venv/bin/python -m src.run_pipeline --season 2024 --month 6; echo "exit=$?"     # ok run
  .venv/bin/python -m src.run_pipeline --season 2024 --month 6; echo "exit=$?"     # idempotency (same counts)
  crontab -e   # add the line from deploy/crontab.txt
EOF
