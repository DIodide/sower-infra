# Tier-2 screenshot investigation: a headless Claude Agent SDK run packaged as
# a Cloud Run Job. The api triggers executions (run.jobs.runWithOverrides with
# a TASK_ID env override) — but only when local.screenshot_investigation_enabled
# (run.tf) is true, so this Job sits DORMANT until that flag flips and CI has
# pushed the investigator image
# (us-east1-docker.pkg.dev/sower-production/sower/investigator:<sha>).
resource "google_cloud_run_v2_job" "sower_investigator" {
  name     = "sower-investigator"
  location = var.region

  template {
    template {
      service_account = google_service_account.sower_api.email

      # The investigation handler dedupes on task id, so one retry is safe.
      max_retries = 1
      # Form-discovery renders a page in headless Chromium (slower than the
      # screenshot vision path), so allow generous headroom.
      timeout = "900s"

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
            cpu = "2"
            # Headless Chromium (form discovery) + the Agent SDK subprocess —
            # 2Gi/2CPU keeps page rendering + the agent comfortable.
            memory = "2Gi"
          }
        }

        env {
          name  = "SOWER_ENV"
          value = "production"
        }
        env {
          name  = "GCP_PROJECT_ID"
          value = var.project_id
        }
        env {
          name  = "GCP_REGION"
          value = var.region
        }
        env {
          name  = "VAULT_BUCKET"
          value = google_storage_bucket.vault.name
        }
        env {
          # Api base URL the Job POSTs investigation results back to.
          name  = "API_BASE"
          value = local.service_url
        }
        env {
          name  = "CLAUDE_CONFIG_DIR"
          value = "/tmp/.claude"
        }
        env {
          name  = "HOME"
          value = "/home/node"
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
        env {
          # Secret: managed outside Terraform ('claude-code-oauth-token').
          # NOTE: deliberately no ANTHROPIC_API_KEY anywhere on this Job — it
          # would take precedence over the OAuth token in the SDK's auth chain.
          name = "CLAUDE_CODE_OAUTH_TOKEN"
          value_source {
            secret_key_ref {
              secret  = data.google_secret_manager_secret.claude_code_oauth_token.secret_id
              version = "latest"
            }
          }
        }
      }
    }
  }

  lifecycle {
    # CI deploys new images with gcloud; Terraform must not roll them back.
    ignore_changes = [template[0].template[0].containers[0].image]
  }

  depends_on = [
    google_project_service.apis,
    google_project_iam_member.api_secret_accessor,
    google_secret_manager_secret_version.database_url_placeholder,
    google_secret_manager_secret_version.ingest_api_key,
  ]
}

# Least-privilege role for the api to START the Job WITH overrides. The trigger
# always passes a TASK_ID container override, which requires
# run.jobs.runWithOverrides — NOT granted by roles/run.invoker (that only covers
# run.jobs.run, i.e. running with no overrides). A 2-permission custom role
# beats roles/run.developer, which would also let the SA edit/delete the Job.
resource "google_project_iam_custom_role" "job_runner_with_overrides" {
  role_id     = "sowerJobRunnerWithOverrides"
  title       = "Sower Job Runner (with overrides)"
  description = "Start Cloud Run Job executions, including with container overrides."
  permissions = ["run.jobs.run", "run.jobs.runWithOverrides"]
}

# Bind that custom role to the api SA on THIS job only (resource-scoped).
resource "google_cloud_run_v2_job_iam_member" "api_invokes_investigator" {
  project  = var.project_id
  location = google_cloud_run_v2_job.sower_investigator.location
  name     = google_cloud_run_v2_job.sower_investigator.name
  role     = google_project_iam_custom_role.job_runner_with_overrides.id
  member   = "serviceAccount:${google_service_account.sower_api.email}"
}

# Resume editor: clones DIodide/portfolio, runs tectonic + (for 'agent' runs)
# a Claude Agent SDK session, commits + pushes, publishes compiled PDFs to the
# vault. Same CI-owns-the-image split as the investigator.
resource "google_cloud_run_v2_job" "sower_resume_editor" {
  name     = "sower-resume-editor"
  location = var.region

  template {
    template {
      service_account = google_service_account.sower_api.email

      max_retries = 0 # git pushes are not idempotent enough to blind-retry
      timeout     = "900s"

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
            cpu    = "2"
            memory = "2Gi" # tectonic + the Agent SDK subprocess
          }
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
          name  = "CLAUDE_CONFIG_DIR"
          value = "/tmp/.claude"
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
          name = "GITHUB_PORTFOLIO_TOKEN"
          value_source {
            secret_key_ref {
              secret  = data.google_secret_manager_secret.github_portfolio_token.secret_id
              version = "latest"
            }
          }
        }
        env {
          # NOTE: deliberately no ANTHROPIC_API_KEY on this Job — it would
          # override the OAuth token in the SDK's auth chain.
          name = "CLAUDE_CODE_OAUTH_TOKEN"
          value_source {
            secret_key_ref {
              secret  = data.google_secret_manager_secret.claude_code_oauth_token.secret_id
              version = "latest"
            }
          }
        }
      }
    }
  }

  lifecycle {
    ignore_changes = [template[0].template[0].containers[0].image]
  }

  depends_on = [
    google_project_service.apis,
    google_project_iam_member.api_secret_accessor,
    google_secret_manager_secret_version.database_url_placeholder,
  ]
}

# The api (running as sower-api) starts resume-editor executions with a
# RESUME_RUN_ID override — same custom role as the investigator.
resource "google_cloud_run_v2_job_iam_member" "api_invokes_resume_editor" {
  project  = var.project_id
  location = google_cloud_run_v2_job.sower_resume_editor.location
  name     = google_cloud_run_v2_job.sower_resume_editor.name
  role     = google_project_iam_custom_role.job_runner_with_overrides.id
  member   = "serviceAccount:${google_service_account.sower_api.email}"
}
