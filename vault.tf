# Document vault: GCS bucket for resumes/cover letters uploaded via the
# dashboard and read by the api during dry-run payload construction
# (@sower/storage GCS driver, selected by the VAULT_BUCKET env var).
resource "google_storage_bucket" "vault" {
  name     = "sower-production-vault"
  location = var.region

  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  depends_on = [google_project_service.apis]
}

# Both sower-api and sower-dashboard run as the sower-api service account
# (run.tf / run-dashboard.tf both set service_account to
# google_service_account.sower_api.email), so this single bucket-scoped
# binding grants object read/write to BOTH runtime services.
resource "google_storage_bucket_iam_member" "vault_object_admin" {
  bucket = google_storage_bucket.vault.name
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.sower_api.email}"
}
