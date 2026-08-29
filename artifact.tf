resource "google_artifact_registry_repository" "sower" {
  location      = var.region
  repository_id = "sower"
  description   = "Container images for the sower job-application system"
  format        = "DOCKER"

  # CI pushes 4 images per merge (two of them huge: Chromium, tectonic) and
  # nothing ever pruned — 42 GB in the first 10 days. Delete images older
  # than 30 days, EXCEPT each package's 5 most recent versions (KEEP beats
  # DELETE), so currently-deployed digests are always retained.
  cleanup_policy_dry_run = false
  cleanup_policies {
    id     = "delete-stale"
    action = "DELETE"
    condition {
      older_than = "2592000s" # 30 days
    }
  }
  cleanup_policies {
    id     = "keep-recent-5"
    action = "KEEP"
    most_recent_versions {
      keep_count = 5
    }
  }

  depends_on = [google_project_service.apis]
}
