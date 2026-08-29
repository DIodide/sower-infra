data "google_project" "project" {
  project_id = var.project_id
}

locals {
  # Deterministic Cloud Run URL (project-number format), known before the
  # service exists so scheduler + env vars can reference it without a cycle.
  service_url = "https://sower-api-${data.google_project.project.number}.${var.region}.run.app"
  # Same deterministic form for the dashboard — used for #ingest task links.
  dashboard_url = "https://${var.dashboard_domain}" # the IAP-mapped alias, not the raw run.app host
  # And for the compile-preview service (compile.tf) — the api needs the URL
  # both as target and as the OIDC token audience.
  compile_service_url = "https://sower-resume-compile-${data.google_project.project.number}.${var.region}.run.app"

  # Discord identifiers are NOT secrets (the bot token is — see Secret Manager
  # env below), but they name a private server, so they come from tfvars.
  discord_app_id      = var.discord.app_id
  discord_public_key  = var.discord.public_key
  discord_channel_map = jsonencode(var.discord.channel_map)
  # Channel the Discord ingest poll reads job links from. Fill in once the
  # #ingest channel exists (and the bot has read/react/send + the Message
  # Content Intent is enabled). Empty = the ingest poll + its cron stay off.
  discord_ingest_channel_id = var.discord.ingest_channel_id
  # Deadline alerts: the #alerts channel + the user to @-mention. Empty channel
  # = the alerts endpoint + its midnight cron stay off.
  discord_alerts_channel_id     = var.discord.alerts_channel_id
  discord_alert_mention_user_id = var.discord.alert_mention_user_id
  # Weekly digest destinations: the #digest channel (created by the bot,
  # 2026-07-22) and the email recipient. Empty channel = the digest cron
  # stays off; the endpoint additionally skips unset legs.
  discord_digest_channel_id = var.discord.digest_channel_id
  digest_email_to           = var.digest_email_to
  # Resume editor (jobs.tf): the api triggers sync/ask/edit runs when true.
  resume_editor_enabled = true

  # Tier-2 screenshot investigation (jobs.tf). false = the api never triggers
  # the sower-investigator Job; flip to true once the investigator image is
  # built + pushed by CI and the Job exists.
  screenshot_investigation_enabled = true
}

resource "google_cloud_run_v2_service" "sower_api" {
  name     = "sower-api"
  location = var.region
  ingress  = "INGRESS_TRAFFIC_ALL"

  template {
    service_account = google_service_account.sower_api.email

    scaling {
      min_instance_count = 0
      max_instance_count = 2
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
          cpu = "1"
          # 1Gi: the follow-up judge spawns the Agent SDK subprocess in-request;
          # 512Mi OOM-killed the instance mid-audit (observed live).
          memory = "1Gi"
        }
        # Request-based billing. The provider default (false) means "CPU
        # always allocated", and the 2-minute Discord poll never lets the
        # instance idle out — ~$50/mo for an api whose work is ALL
        # request-driven (crons and Cloud Tasks arrive as HTTP; handlers
        # await every side effect before responding — verified, including
        # Discord interactions and the api-call recorder chain).
        cpu_idle = true
      }

      env {
        name  = "SOWER_ENV"
        value = "production"
      }
      env {
        name  = "QUEUE_DRIVER"
        value = "cloud-tasks"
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
        name  = "TASKS_QUEUE"
        value = google_cloud_tasks_queue.apply_queue.name
      }
      env {
        name  = "TASKS_TARGET_BASE_URL"
        value = local.service_url
      }
      env {
        name  = "SIMPLIFY_TERMS"
        value = "Summer 2027"
      }
      env {
        name  = "SOWER_SUBMIT_ENABLED"
        value = "false"
      }
      env {
        name  = "VAULT_BUCKET"
        value = google_storage_bucket.vault.name
      }
      env {
        name  = "DISCORD_PUBLIC_KEY"
        value = local.discord_public_key
      }
      env {
        name  = "DISCORD_APP_ID"
        value = local.discord_app_id
      }
      env {
        name  = "DISCORD_CHANNEL_MAP"
        value = local.discord_channel_map
      }
      env {
        name  = "DISCORD_INGEST_CHANNEL_ID"
        value = local.discord_ingest_channel_id
      }
      env {
        name  = "DISCORD_ALERTS_CHANNEL_ID"
        value = local.discord_alerts_channel_id
      }
      env {
        name  = "DISCORD_ALERT_MENTION_USER_ID"
        value = local.discord_alert_mention_user_id
      }
      env {
        name  = "DISCORD_DIGEST_CHANNEL_ID"
        value = local.discord_digest_channel_id
      }
      env {
        name  = "DIGEST_EMAIL_TO"
        value = local.digest_email_to
      }
      env {
        # Dormant until the investigator image exists (see jobs.tf).
        name  = "SCREENSHOT_INVESTIGATION_ENABLED"
        value = tostring(local.screenshot_investigation_enabled)
      }
      env {
        name  = "INVESTIGATOR_JOB_NAME"
        value = google_cloud_run_v2_job.sower_investigator.name
      }
      env {
        # Base URL used to build clickable dashboard task links in the Discord
        # #ingest replies (IAP-gated; the user authenticates when clicking).
        name  = "DASHBOARD_BASE_URL"
        value = local.dashboard_url
      }
      env {
        name  = "RESUME_EDITOR_ENABLED"
        value = tostring(local.resume_editor_enabled)
      }
      env {
        name  = "RESUME_EDITOR_JOB_NAME"
        value = google_cloud_run_v2_job.sower_resume_editor.name
      }
      env {
        # Public host for resume share links (mapped to this service).
        name  = "PUBLIC_API_BASE_URL"
        value = "https://${var.resume_domain}"
      }
      env {
        # LaTeX compile-preview service (compile.tf); also the OIDC audience.
        name  = "COMPILE_SERVICE_URL"
        value = local.compile_service_url
      }
      env {
        name = "GMAIL_CLIENT_ID"
        value_source {
          secret_key_ref {
            secret  = data.google_secret_manager_secret.gmail_client_id.secret_id
            version = "latest"
          }
        }
      }
      env {
        name = "GMAIL_CLIENT_SECRET"
        value_source {
          secret_key_ref {
            secret  = data.google_secret_manager_secret.gmail_client_secret.secret_id
            version = "latest"
          }
        }
      }
      env {
        # Completes the calendar-sync gate (client id + secret + this).
        name = "GOOGLE_CALENDAR_REFRESH_TOKEN"
        value_source {
          secret_key_ref {
            secret  = data.google_secret_manager_secret.google_calendar_refresh_token.secret_id
            version = "latest"
          }
        }
      }
      env {
        # Job-notes scratchpad mirror: the api writes
        # private/jobs/<company>/<role>/scratchpad.md to DIodide/portfolio
        # via the Contents API (same PAT the resume-editor Job uses).
        name = "GITHUB_PORTFOLIO_TOKEN"
        value_source {
          secret_key_ref {
            secret  = data.google_secret_manager_secret.github_portfolio_token.secret_id
            version = "latest"
          }
        }
      }
      env {
        # Second accepted x-api-key for sower-cli (revocable independently).
        name = "CLI_API_KEY"
        value_source {
          secret_key_ref {
            secret  = data.google_secret_manager_secret.sower_cli_token.secret_id
            version = "latest"
          }
        }
      }
      env {
        # Follow-up classification judge (LLM pass over matched inbox mail).
        # NOTE: no ANTHROPIC_API_KEY on this service — it would override the
        # OAuth token in the SDK auth chain.
        name = "CLAUDE_CODE_OAUTH_TOKEN"
        value_source {
          secret_key_ref {
            secret  = data.google_secret_manager_secret.claude_code_oauth_token.secret_id
            version = "latest"
          }
        }
      }
      env {
        # Follow-up email ingest gate (see secrets.tf note on token expiry).
        name = "GMAIL_REFRESH_TOKEN"
        value_source {
          secret_key_ref {
            secret  = data.google_secret_manager_secret.gmail_refresh_token.secret_id
            version = "latest"
          }
        }
      }
      env {
        # Secret: managed outside Terraform in Secret Manager ('discord-bot-token').
        name = "DISCORD_BOT_TOKEN"
        value_source {
          secret_key_ref {
            secret  = data.google_secret_manager_secret.discord_bot_token.secret_id
            version = "latest"
          }
        }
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
    google_secret_manager_secret_version.database_url_placeholder,
    google_secret_manager_secret_version.ingest_api_key,
  ]
}

# Public ingress: the app enforces its own x-api-key auth on mutating routes.
# TODO(hardening): switch to OIDC-authenticated invocation (see README).
resource "google_cloud_run_v2_service_iam_member" "public_invoker" {
  project  = var.project_id
  location = google_cloud_run_v2_service.sower_api.location
  name     = google_cloud_run_v2_service.sower_api.name
  role     = "roles/run.invoker"
  member   = "allUsers"
}
