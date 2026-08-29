variable "project_id" {
  description = "GCP project ID."
  type        = string
  default     = "sower-production"
}

variable "region" {
  description = "GCP region for regional resources."
  type        = string
  default     = "us-east1"
}

variable "github_owner" {
  description = "GitHub owner (user or org) allowed to authenticate via Workload Identity Federation."
  type        = string
  default     = "DIodide"
}

variable "github_repo" {
  description = "GitHub repository (within github_owner) allowed to impersonate the deployer service account."
  type        = string
  default     = "sower"
}

# ---------------------------------------------------------------------------
# Deployment identity. These name the operator — their accounts, domains and
# Discord app — rather than the shape of the infrastructure, so they carry no
# defaults and their values live in terraform.tfvars, which is gitignored.
# Copy terraform.tfvars.example to terraform.tfvars and fill it in.
# ---------------------------------------------------------------------------

variable "dashboard_domain" {
  description = "Hostname mapped to the dashboard service (the IAP-fronted alias)."
  type        = string
}

variable "resume_domain" {
  description = "Public hostname for resume share links, mapped to the api service."
  type        = string
}

variable "dashboard_iap_members" {
  description = "IAM members allowed through IAP to the dashboard, each 'user:<email>'."
  type        = list(string)
}

variable "digest_email_to" {
  description = "Recipient of the weekly digest email. Empty skips that leg."
  type        = string
}

variable "discord" {
  description = <<-EOT
    Discord app and channel identifiers. Not secrets — the bot token is, and
    lives in Secret Manager — but they name a private server and its owner, so
    they stay out of the repo. An empty channel id disables that feature and
    its cron.
  EOT
  type = object({
    app_id     = string
    public_key = string
    channel_map = object({
      greenhouse = string
      ashby      = string
      lever      = string
      workday    = string
    })
    ingest_channel_id     = string
    alerts_channel_id     = string
    alert_mention_user_id = string
    digest_channel_id     = string
  })
}
