# Dashboard: Next.js on Cloud Run behind IAP (Google sign-in, allowlist below).
# NOT publicly invokable — only the IAP service agent may reach it.
# iapEnabled itself is asserted by CI on every deploy (gcloud run deploy --iap);
# this provider version has no iap_enabled attribute yet (TODO: manage in TF
# once available).

resource "google_cloud_run_v2_service" "sower_dashboard" {
  name     = "sower-dashboard"
  location = var.region
  ingress  = "INGRESS_TRAFFIC_ALL"

  template {
    service_account = google_service_account.sower_api.email

    scaling {
      min_instance_count = 0
      max_instance_count = 1
    }

    volumes {
      name = "cloudsql"
      cloud_sql_instance {
        instances = [google_sql_database_instance.sower_pg.connection_name]
      }
    }

    containers {
      # Placeholder image; CI owns the real image (see lifecycle below).
      image = "us-docker.pkg.dev/cloudrun/container/hello"

      volume_mounts {
        name       = "cloudsql"
        mount_path = "/cloudsql"
      }

      resources {
        limits = {
          cpu    = "1"
          memory = "512Mi"
        }
        # Request-based billing (provider default is always-allocated).
        # Server-rendering happens entirely in-request.
        cpu_idle = true
      }

      env {
        name  = "SOWER_ENV"
        value = "production"
      }
      env {
        name  = "VAULT_BUCKET"
        value = google_storage_bucket.vault.name
      }
      env {
        # Server actions call the api service (requeue/approve) at this URL.
        name  = "API_BASE_URL"
        value = local.service_url
      }
      env {
        name = "DATABASE_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.database_url.secret_id
            version = "latest"
          }
        }
      }
      env {
        name = "INGEST_API_KEY"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.ingest_api_key.secret_id
            version = "latest"
          }
        }
      }
    }
  }

  lifecycle {
    # CI deploys new images with gcloud; Terraform must not roll them back.
    ignore_changes = [template[0].containers[0].image]
  }

  depends_on = [
    google_project_service.apis,
    google_project_iam_member.api_secret_accessor,
    google_secret_manager_secret_version.ingest_api_key,
  ]
}

# IAP enablement is not modeled by the google 6.x provider, and every apply of
# the service above PUTs it without the flag -> silently disables IAP (verified).
# This self-heal re-asserts iapEnabled=true after every apply so a stray
# `terraform apply` can never leave the dashboard unauthenticated.
# (Clean long-term fix: google provider 7.x adds iap_enabled — upgrade later.)
resource "terraform_data" "dashboard_iap_enable" {
  triggers_replace = [timestamp()]

  provisioner "local-exec" {
    command = <<-EOT
      curl -sf -X PATCH \
        -H "Authorization: Bearer $(gcloud auth print-access-token)" \
        -H "Content-Type: application/json" \
        "https://run.googleapis.com/v2/projects/${var.project_id}/locations/${var.region}/services/${google_cloud_run_v2_service.sower_dashboard.name}?updateMask=iapEnabled" \
        -d '{"iapEnabled": true}' > /dev/null
    EOT
  }

  depends_on = [google_cloud_run_v2_service.sower_dashboard]
}

# The IAP service agent is the ONLY identity allowed to invoke the dashboard.
resource "google_cloud_run_v2_service_iam_member" "dashboard_iap_invoker" {
  project  = var.project_id
  location = google_cloud_run_v2_service.sower_dashboard.location
  name     = google_cloud_run_v2_service.sower_dashboard.name
  role     = "roles/run.invoker"
  member   = "serviceAccount:service-${data.google_project.project.number}@gcp-sa-iap.iam.gserviceaccount.com"
}

# Who may pass IAP's Google sign-in: the owner's accounts, nothing else.
# NOTE: while the OAuth consent screen is in Testing mode, each of these must
# also be a "test user" there (or publish the app) — that check is Google's
# OAuth layer, separate from this IAP allowlist.
resource "google_iap_web_cloud_run_service_iam_member" "dashboard_users" {
  for_each = toset(var.dashboard_iap_members)

  project                = var.project_id
  location               = google_cloud_run_v2_service.sower_dashboard.location
  cloud_run_service_name = google_cloud_run_v2_service.sower_dashboard.name
  role                   = "roles/iap.httpsResourceAccessor"
  member                 = each.value
}

# dashboard_domain -> dashboard. Requires the domain to be Search-Console
# verified by the applying account; the DNS CNAME (-> ghs.googlehosted.com)
# lives with the domain's registrar.
resource "google_cloud_run_domain_mapping" "jobs" {
  location = var.region
  name     = var.dashboard_domain

  metadata {
    namespace = var.project_id
  }

  spec {
    route_name = google_cloud_run_v2_service.sower_dashboard.name
  }
}

output "dashboard_url" {
  description = "Deterministic URL of the sower-dashboard Cloud Run service (behind IAP)."
  value       = "https://sower-dashboard-${data.google_project.project.number}.${var.region}.run.app"
}
