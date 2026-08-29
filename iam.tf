# Runtime service account for the Cloud Run service.
resource "google_service_account" "sower_api" {
  account_id   = "sower-api"
  display_name = "Sower API runtime"
  description  = "Runtime identity of the sower-api Cloud Run service"

  depends_on = [google_project_service.apis]
}

# Deployer service account impersonated by GitHub Actions via WIF.
resource "google_service_account" "github_deployer" {
  account_id   = "github-deployer"
  display_name = "GitHub Actions deployer"
  description  = "Impersonated by GitHub Actions (WIF) to push images and deploy Cloud Run"

  depends_on = [google_project_service.apis]
}

# --- sower-api runtime permissions -----------------------------------------

resource "google_project_iam_member" "api_secret_accessor" {
  project = var.project_id
  role    = "roles/secretmanager.secretAccessor"
  member  = "serviceAccount:${google_service_account.sower_api.email}"
}

resource "google_project_iam_member" "api_tasks_enqueuer" {
  project = var.project_id
  role    = "roles/cloudtasks.enqueuer"
  member  = "serviceAccount:${google_service_account.sower_api.email}"
}

# --- github-deployer permissions --------------------------------------------

resource "google_project_iam_member" "deployer_run_admin" {
  project = var.project_id
  role    = "roles/run.admin"
  member  = "serviceAccount:${google_service_account.github_deployer.email}"
}

resource "google_project_iam_member" "deployer_artifact_writer" {
  project = var.project_id
  role    = "roles/artifactregistry.writer"
  member  = "serviceAccount:${google_service_account.github_deployer.email}"
}

# The deployer must be able to act as the runtime SA to deploy revisions
# that run as sower-api.
resource "google_service_account_iam_member" "deployer_acts_as_api" {
  service_account_id = google_service_account.sower_api.name
  role               = "roles/iam.serviceAccountUser"
  member             = "serviceAccount:${google_service_account.github_deployer.email}"
}
