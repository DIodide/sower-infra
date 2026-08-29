# Cloud SQL Postgres — smallest viable footprint (~$9/mo: db-f1-micro ~$7.67
# + 10GB HDD ~$0.90 + backups at pennies for this data size).
# Cloud Run connects over the built-in Cloud SQL unix socket (/cloudsql/...),
# so no public client access exists: the public IP has zero authorized
# networks and every connection path is IAM-gated (roles/cloudsql.client).

resource "google_sql_database_instance" "sower_pg" {
  name             = "sower-pg"
  database_version = "POSTGRES_17"
  region           = var.region

  # Terraform-level guard: a destroy requires flipping this first.
  deletion_protection = true

  settings {
    edition           = "ENTERPRISE" # ENTERPRISE_PLUS (the PG17 default) rejects shared-core tiers
    tier              = "db-f1-micro"
    availability_type = "ZONAL"
    disk_type         = "PD_HDD"
    disk_size         = 10
    disk_autoresize   = false # cost guardrail: fail loudly instead of growing silently

    backup_configuration {
      enabled    = true
      start_time = "08:00" # ~3am ET
    }

    ip_configuration {
      ipv4_enabled = true # required without a private VPC; no authorized networks -> connector-only access
    }
  }

  depends_on = [google_project_service.apis]
}

resource "google_sql_database" "sower" {
  name     = "sower"
  instance = google_sql_database_instance.sower_pg.name
}

resource "random_password" "db_password" {
  length  = 24
  special = false # keeps the connection URL encoding-free
}

resource "google_sql_user" "app" {
  name     = "sower-app"
  instance = google_sql_database_instance.sower_pg.name
  password = random_password.db_password.result
}

# Cloud Run's runtime SA needs cloudsql.client to use the unix-socket connector.
resource "google_project_iam_member" "api_cloudsql_client" {
  project = var.project_id
  role    = "roles/cloudsql.client"
  member  = "serviceAccount:${google_service_account.sower_api.email}"
}

locals {
  # postgres-js unix-socket form: empty host, socket dir via ?host=
  database_url = "postgres://${google_sql_user.app.name}:${random_password.db_password.result}@localhost/${google_sql_database.sower.name}?host=/cloudsql/${google_sql_database_instance.sower_pg.connection_name}"
}
