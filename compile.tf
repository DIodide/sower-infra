# Resume compile-preview: the SAME image as the sower-resume-editor Job,
# flipped into a stateless HTTP compile server by RESUME_COMPILE_SERVER=1
# (env is Terraform-owned; CI only rolls the image, via `gcloud run services
# update` so a pre-Terraform CI run can never create this service outside
# state). It powers the dashboard's Overleaf-style live preview: the api
# POSTs LaTeX source, gets PDF bytes back — no git, no DB, no secrets.
#
# Locked down: no public invoker; only the api SA may invoke (OIDC). Runs as
# a dedicated zero-permission SA — a compile of user-supplied LaTeX must not
# hold credentials for anything.

resource "google_service_account" "resume_compile" {
  account_id   = "sower-resume-compile"
  display_name = "Sower resume compile-preview (no permissions by design)"
}

resource "google_cloud_run_v2_service" "sower_resume_compile" {
  name     = "sower-resume-compile"
  location = var.region
  ingress  = "INGRESS_TRAFFIC_ALL" # IAM-gated; api invokes over the public URL

  template {
    service_account = google_service_account.resume_compile.email

    scaling {
      min_instance_count = 0
      max_instance_count = 1
    }

    # tectonic is CPU-bound; the server also serializes compiles internally.
    max_instance_request_concurrency = 2
    timeout                          = "120s"

    containers {
      # Placeholder image; CI owns the real image (see lifecycle below). The
      # hello container ignores RESUME_COMPILE_SERVER and serves PORT, so the
      # initial create's revision comes up healthy.
      image = "us-docker.pkg.dev/cloudrun/container/hello"

      resources {
        limits = {
          cpu    = "2"
          memory = "2Gi" # tectonic + fonts headroom, same as the editor Job
        }
        # Request-based billing (provider default is always-allocated); the
        # compile IS the request, nothing runs between requests.
        cpu_idle = true
      }

      env {
        name  = "SOWER_ENV"
        value = "production"
      }
      env {
        name  = "RESUME_COMPILE_SERVER"
        value = "1"
      }
    }
  }

  lifecycle {
    # CI rolls new images with gcloud; Terraform must not roll them back.
    ignore_changes = [template[0].containers[0].image]
  }

  depends_on = [google_project_service.apis]
}

# CI rolls this service's image, and updating a service requires actAs on
# its runtime SA — same binding the deployer holds for the api SA (iam.tf).
resource "google_service_account_iam_member" "deployer_acts_as_compile" {
  service_account_id = google_service_account.resume_compile.name
  role               = "roles/iam.serviceAccountUser"
  member             = "serviceAccount:${google_service_account.github_deployer.email}"
}

# Only the api may invoke — the dashboard/browser never reaches this
# directly; the api proxies with an OIDC identity token.
resource "google_cloud_run_v2_service_iam_member" "api_invokes_compile" {
  project  = var.project_id
  location = google_cloud_run_v2_service.sower_resume_compile.location
  name     = google_cloud_run_v2_service.sower_resume_compile.name
  role     = "roles/run.invoker"
  member   = "serviceAccount:${google_service_account.sower_api.email}"
}
