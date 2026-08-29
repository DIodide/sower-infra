resource "google_cloud_scheduler_job" "simplify_poll" {
  name        = "simplify-poll"
  description = "Hourly poll of the Summer 2027 listing source(s); auto-ingests supported platforms and records an ingestion_runs row."
  region      = var.region
  # Hourly, on the hour (UTC). The poll is idempotent (dedupe by
  # platform:tenant:externalId), so re-runs are cheap.
  schedule  = "0 * * * *"
  time_zone = "Etc/UTC"

  http_target {
    http_method = "POST"
    uri         = "${local.service_url}/sources/simplify/poll"
    body        = base64encode("{}")

    headers = {
      "Content-Type" = "application/json"
      "x-api-key"    = random_password.ingest_api_key.result
    }
  }

  depends_on = [google_project_service.apis]
}

# Polls the Discord #ingest channel for pasted job links. Only created once an
# ingest channel is configured (local.discord_ingest_channel_id in run.tf) —
# the poll is a fast no-op without it, so there's no point scheduling it.
resource "google_cloud_scheduler_job" "discord_poll" {
  count       = local.discord_ingest_channel_id != "" ? 1 : 0
  name        = "discord-poll"
  description = "Reads job links pasted into the Discord #ingest channel and ingests them (react + reply)."
  region      = var.region
  # Every 2 minutes. Idempotent: a processed message carries the bot's reaction,
  # so re-polls skip it, and ingestJob dedupes.
  schedule  = "*/2 * * * *"
  time_zone = "Etc/UTC"

  http_target {
    http_method = "POST"
    uri         = "${local.service_url}/sources/discord/poll"
    body        = base64encode("{}")

    headers = {
      "Content-Type" = "application/json"
      "x-api-key"    = random_password.ingest_api_key.result
    }
  }

  depends_on = [google_project_service.apis]
}

# Midnight-ET deadline alerts: pings the user in #alerts for every task whose
# effective deadline (user due date, else posting deadline) is today. Only
# created once the alerts channel is configured; the endpoint additionally
# no-ops without it, and per-task DEADLINE_ALERT events dedupe re-runs.
# Follow-up email ingest: match post-application mail (OA invites,
# interviews, offers, rejections) to sent applications every 6h. The
# endpoint self-gates on the Gmail OAuth triple and dedupes on message id.
resource "google_cloud_scheduler_job" "inbox_followups_poll" {
  name        = "inbox-followups-poll"
  description = "Post-application email ingest into followups."
  region      = var.region
  schedule    = "0 */6 * * *"
  time_zone   = "America/New_York"

  http_target {
    http_method = "POST"
    uri         = "${local.service_url}/inbox/followups/poll"
    body        = base64encode("{}")

    headers = {
      "Content-Type" = "application/json"
      "x-api-key"    = random_password.ingest_api_key.result
    }
  }

  depends_on = [google_project_service.apis]
}

# Weekly digest: Sunday 6 PM ET — the week reviewed, the next one planned.
# Posts to #digest and emails; each leg self-gates in the endpoint.
resource "google_cloud_scheduler_job" "weekly_digest" {
  count       = local.discord_digest_channel_id != "" ? 1 : 0
  name        = "weekly-digest"
  description = "Weekly pipeline digest to the Discord #digest channel + email."
  region      = var.region
  schedule    = "0 18 * * 0"
  time_zone   = "America/New_York"

  http_target {
    http_method = "POST"
    uri         = "${local.service_url}/digest/weekly"
    body        = base64encode("{}")

    headers = {
      "Content-Type" = "application/json"
      "x-api-key"    = random_password.ingest_api_key.result
    }
  }

  depends_on = [google_project_service.apis]
}

resource "google_cloud_scheduler_job" "deadline_alerts" {
  count       = local.discord_alerts_channel_id != "" ? 1 : 0
  name        = "deadline-alerts"
  description = "Daily midnight-ET due-today alert to the Discord #alerts channel."
  region      = var.region
  schedule    = "0 0 * * *"
  time_zone   = "America/New_York"

  http_target {
    http_method = "POST"
    uri         = "${local.service_url}/alerts/deadlines"
    body        = base64encode("{}")

    headers = {
      "Content-Type" = "application/json"
      "x-api-key"    = random_password.ingest_api_key.result
    }
  }

  depends_on = [google_project_service.apis]
}
