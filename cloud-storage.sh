#!/usr/bin/env bash
set -euo pipefail

export PROJECT_ID="kms-lab-projects"
export REPO="skm1970/cloud-storage"
export TF_STATE_BUCKET="${PROJECT_ID}-tf-state"
export TF_STATE_REGION="us-central1"
export SA_NAME="gha-terraform-sa"
export SA_EMAIL="${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"

# 1. Enable required APIs (GCS, WIF, ILB, Certificate Manager, Private CA / CAS)
gcloud services enable \
  iamcredentials.googleapis.com \
  cloudresourcemanager.googleapis.com \
  storage.googleapis.com \
  compute.googleapis.com \
  certificatemanager.googleapis.com \
  privateca.googleapis.com \
  serviceusage.googleapis.com \
  --project="${PROJECT_ID}"

# 2. Create Service Account (if it doesn't already exist) and grant IAM roles
gcloud iam service-accounts describe "${SA_EMAIL}" --project="${PROJECT_ID}" >/dev/null 2>&1 || \
  gcloud iam service-accounts create "${SA_NAME}" \
    --display-name="GitHub Actions Terraform SA" \
    --project="${PROJECT_ID}"

ROLES=(
  "roles/storage.admin"
  "roles/compute.loadBalancerAdmin"
  "roles/compute.networkAdmin"
  "roles/compute.securityAdmin"
  "roles/certificatemanager.editor"
  "roles/privateca.admin"
  "roles/serviceusage.serviceUsageConsumer"
)

for ROLE in "${ROLES[@]}"; do
  gcloud projects add-iam-policy-binding "${PROJECT_ID}" \
    --member="serviceAccount:${SA_EMAIL}" \
    --role="${ROLE}" \
    --condition=None >/dev/null
done

# 3. Create remote Terraform state bucket (versioned, private)
if ! gcloud storage buckets describe "gs://${TF_STATE_BUCKET}" --project="${PROJECT_ID}" >/dev/null 2>&1; then
  gcloud storage buckets create "gs://${TF_STATE_BUCKET}" \
    --project="${PROJECT_ID}" \
    --location="${TF_STATE_REGION}" \
    --uniform-bucket-level-access \
    --public-access-prevention
  gcloud storage buckets update "gs://${TF_STATE_BUCKET}" \
    --versioning \
    --project="${PROJECT_ID}"
fi

# 4. Create Workload Identity Pool (if it doesn't already exist)
gcloud iam workload-identity-pools describe "github-pool" \
  --project="${PROJECT_ID}" \
  --location="global" >/dev/null 2>&1 || \
  gcloud iam workload-identity-pools create "github-pool" \
    --project="${PROJECT_ID}" \
    --location="global" \
    --display-name="GitHub Actions Pool"

# 5. Create OIDC Provider restricted to your repo (if it doesn't already exist)
gcloud iam workload-identity-pools providers describe "github-provider" \
  --project="${PROJECT_ID}" \
  --location="global" \
  --workload-identity-pool="github-pool" >/dev/null 2>&1 || \
  gcloud iam workload-identity-pools providers create-oidc "github-provider" \
    --project="${PROJECT_ID}" \
    --location="global" \
    --workload-identity-pool="github-pool" \
    --display-name="GitHub Provider" \
    --issuer-uri="https://token.actions.githubusercontent.com" \
    --attribute-mapping="google.subject=assertion.sub,attribute.repository=assertion.repository" \
    --attribute-condition="assertion.repository=='${REPO}'"

# 6. Get Project Number and bind the pool to the Service Account
PROJECT_NUMBER=$(gcloud projects describe "${PROJECT_ID}" --format="value(projectNumber)")

gcloud iam service-accounts add-iam-policy-binding \
  "${SA_EMAIL}" \
  --project="${PROJECT_ID}" \
  --role="roles/iam.workloadIdentityUser" \
  --member="principalSet://iam.googleapis.com/projects/${PROJECT_NUMBER}/locations/global/workloadIdentityPools/github-pool/attribute.repository/${REPO}"

# 7. Print values to configure as GitHub repository variables
WIF_PROVIDER=$(gcloud iam workload-identity-pools providers describe "github-provider" \
  --project="${PROJECT_ID}" \
  --location="global" \
  --workload-identity-pool="github-pool" \
  --format="value(name)")

echo ""
echo "Configure these GitHub repository variables (Settings -> Secrets and variables -> Actions -> Variables):"
echo "  GCP_PROJECT_ID      = ${PROJECT_ID}"
echo "  GCP_SERVICE_ACCOUNT = ${SA_EMAIL}"
echo "  GCP_WIF_PROVIDER    = ${WIF_PROVIDER}"
echo "  TF_STATE_BUCKET     = ${TF_STATE_BUCKET}"
echo "  ILB_DOMAIN_NAME     = <your-internal-domain-e.g.-app.internal.example.com>"
