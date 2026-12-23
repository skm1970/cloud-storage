#!/usr/bin/env bash
set -euo pipefail

# Safely destroys Terraform-managed resources for this repository if their
# remote state and resources exist in Google Cloud.
#
# Usage:
#   ./scripts/destroy.sh \
#     --project-id kms-lab-projects \
#     --state-bucket kms-lab-projects-tf-state \
#     --environment dev \
#     --region us-central1 \
#     --stack all \
#     [--domain-name app.internal.example.com] \
#     [--force-destroy-bucket] \
#     [--yes]

PROJECT_ID=""
STATE_BUCKET=""
ENVIRONMENT=""
REGION=""
STACK="all"
DOMAIN_NAME=""
FORCE_DESTROY_BUCKET="false"
AUTO_APPROVE="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --project-id) PROJECT_ID="$2"; shift 2 ;;
    --state-bucket) STATE_BUCKET="$2"; shift 2 ;;
    --environment) ENVIRONMENT="$2"; shift 2 ;;
    --region) REGION="$2"; shift 2 ;;
    --stack) STACK="$2"; shift 2 ;;
    --domain-name) DOMAIN_NAME="$2"; shift 2 ;;
    --force-destroy-bucket) FORCE_DESTROY_BUCKET="true"; shift ;;
    --yes) AUTO_APPROVE="true"; shift ;;
    -h|--help)
      sed -n '3,16p' "$0"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

if [[ -z "${PROJECT_ID}" || -z "${STATE_BUCKET}" || -z "${ENVIRONMENT}" || -z "${REGION}" ]]; then
  echo "Error: --project-id, --state-bucket, --environment, and --region are required." >&2
  exit 1
fi

case "${ENVIRONMENT}" in
  dev|test|prod) ;;
  *) echo "Error: --environment must be one of: dev, test, prod." >&2; exit 1 ;;
esac

case "${REGION}" in
  us-central1|us-east1) ;;
  *) echo "Error: --region must be either us-central1 or us-east1." >&2; exit 1 ;;
esac

case "${STACK}" in
  all|ilb|gcs-bucket) ;;
  *) echo "Error: --stack must be one of: all, ilb, gcs-bucket." >&2; exit 1 ;;
esac

if [[ "${AUTO_APPROVE}" != "true" ]]; then
  read -r -p "Type DESTROY to confirm deleting ${STACK} resources in ${PROJECT_ID} (${ENVIRONMENT}/${REGION}): " answer
  if [[ "${answer}" != "DESTROY" ]]; then
    echo "Aborted."
    exit 1
  fi
fi

# Fallback valid FQDN so terraform-ilb variable validation passes during destroy
# even if ILB_DOMAIN_NAME is no longer configured.
DOMAIN_NAME="${DOMAIN_NAME:-placeholder.internal.example.com}"

summary() {
  local line="$1"
  echo "${line}"
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    echo "${line}" >> "${GITHUB_STEP_SUMMARY}"
  fi
}

state_exists() {
  local prefix="$1"
  gcloud storage objects describe \
    "gs://${STATE_BUCKET}/${prefix}/default.tfstate" \
    --project="${PROJECT_ID}" >/dev/null 2>&1
}

check_orphaned_ilb() {
  local name_prefix="${ENVIRONMENT}-${REGION}"
  local found=0
  if gcloud compute service-attachments describe "${name_prefix}-ilb-psc" \
    --region="${REGION}" --project="${PROJECT_ID}" >/dev/null 2>&1; then
    summary "- ⚠️ Orphaned PSC Service Attachment found without Terraform state: \`${name_prefix}-ilb-psc\`"
    found=1
  fi
  if gcloud compute forwarding-rules describe "${name_prefix}-ilb-fr" \
    --region="${REGION}" --project="${PROJECT_ID}" >/dev/null 2>&1; then
    summary "- ⚠️ Orphaned forwarding rule found without Terraform state: \`${name_prefix}-ilb-fr\`"
    found=1
  fi
  if gcloud privateca pools describe "${name_prefix}-ilb-ca-pool" \
    --location="${REGION}" --project="${PROJECT_ID}" >/dev/null 2>&1; then
    summary "- ⚠️ Orphaned CAS CA pool found without Terraform state: \`${name_prefix}-ilb-ca-pool\`"
    found=1
  fi
  if [[ "${found}" -eq 1 ]]; then
    summary "  Import into state or remove manually before re-running."
  fi
}

check_orphaned_bucket() {
  local bucket_name="${PROJECT_ID}-${ENVIRONMENT}-${REGION}-data"
  if gcloud storage buckets describe "gs://${bucket_name}" --project="${PROJECT_ID}" >/dev/null 2>&1; then
    summary "- ⚠️ Orphaned GCS bucket found without Terraform state: \`gs://${bucket_name}\` (import or remove manually)."
  fi
}

destroy_ilb() {
  local dir="./terraform-ilb"
  local prefix="ilb/${ENVIRONMENT}/${REGION}"

  echo "=== [ILB] Checking remote state gs://${STATE_BUCKET}/${prefix}/default.tfstate ==="
  if ! state_exists "${prefix}"; then
    summary "- **ILB stack (\`${ENVIRONMENT}/${REGION}\`)**: skipped (no Terraform state found)."
    check_orphaned_ilb
    return 0
  fi

  export TF_VAR_project_id="${PROJECT_ID}"
  export TF_VAR_region="${REGION}"
  export TF_VAR_environment="${ENVIRONMENT}"
  export TF_VAR_domain_name="${DOMAIN_NAME}"
  export TF_VAR_ca_deletion_protection="false"

  terraform -chdir="${dir}" init -reconfigure -input=false \
    -backend-config="bucket=${STATE_BUCKET}" \
    -backend-config="prefix=${prefix}"

  local resources
  resources="$(terraform -chdir="${dir}" state list || true)"
  if [[ -z "${resources}" ]]; then
    summary "- **ILB stack (\`${ENVIRONMENT}/${REGION}\`)**: skipped (state is empty)."
    return 0
  fi

  # Disable deletion protection on the CAS Root CA before destroy so it can be deleted cleanly.
  if printf '%s\n' "${resources}" | grep -Fq 'google_privateca_certificate_authority.ilb_root_ca[0]'; then
    echo "=== [ILB] Disabling CAS Root CA deletion protection ==="
    terraform -chdir="${dir}" apply -auto-approve -input=false \
      -target='google_privateca_certificate_authority.ilb_root_ca[0]'
  fi

  echo "=== [ILB] Destroying Terraform resources ==="
  terraform -chdir="${dir}" destroy -auto-approve -input=false
  summary "- **ILB stack (\`${ENVIRONMENT}/${REGION}\`)**: destroyed."
}

destroy_gcs_bucket() {
  local dir="./terraform"
  local prefix="gcs-bucket/${ENVIRONMENT}/${REGION}"
  local bucket_name="${PROJECT_ID}-${ENVIRONMENT}-${REGION}-data"

  echo "=== [GCS] Checking remote state gs://${STATE_BUCKET}/${prefix}/default.tfstate ==="
  if ! state_exists "${prefix}"; then
    summary "- **GCS bucket stack (\`${ENVIRONMENT}/${REGION}\`)**: skipped (no Terraform state found)."
    check_orphaned_bucket
    return 0
  fi

  export TF_VAR_project_id="${PROJECT_ID}"
  export TF_VAR_region="${REGION}"
  export TF_VAR_environment="${ENVIRONMENT}"
  export TF_VAR_force_destroy="${FORCE_DESTROY_BUCKET}"

  terraform -chdir="${dir}" init -reconfigure -input=false \
    -backend-config="bucket=${STATE_BUCKET}" \
    -backend-config="prefix=${prefix}"

  local resources
  resources="$(terraform -chdir="${dir}" state list || true)"
  if [[ -z "${resources}" ]]; then
    summary "- **GCS bucket stack (\`${ENVIRONMENT}/${REGION}\`)**: skipped (state is empty)."
    return 0
  fi

  if [[ "${FORCE_DESTROY_BUCKET}" == "true" ]]; then
    if gcloud storage buckets describe "gs://${bucket_name}" --project="${PROJECT_ID}" >/dev/null 2>&1; then
      echo "=== [GCS] Emptying gs://${bucket_name} before destroy ==="
      gcloud storage rm --recursive "gs://${bucket_name}/**" --project="${PROJECT_ID}" >/dev/null 2>&1 || true
    fi
  fi

  echo "=== [GCS] Destroying Terraform resources ==="
  terraform -chdir="${dir}" destroy -auto-approve -input=false
  summary "- **GCS bucket stack (\`${ENVIRONMENT}/${REGION}\`)**: destroyed."
}

summary "### Terraform Destroy Summary (\`${ENVIRONMENT}\` / \`${REGION}\` / stack: \`${STACK}\`)"

# Destroy ILB first, then GCS bucket. The TF_STATE_BUCKET itself is intentionally preserved.
if [[ "${STACK}" == "all" || "${STACK}" == "ilb" ]]; then
  destroy_ilb
fi

if [[ "${STACK}" == "all" || "${STACK}" == "gcs-bucket" ]]; then
  destroy_gcs_bucket
fi

summary "- **Note**: Remote state bucket \`gs://${STATE_BUCKET}\` is intentionally preserved."
