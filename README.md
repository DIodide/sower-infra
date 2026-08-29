# sower-infra

Terraform for the [sower](https://github.com/DIodide/sower) job-application
automation system. Targets GCP project `sower-production` in `us-east1`.

## What this manages

| File | Resources |
| --- | --- |
| `apis.tf` | Enables required GCP APIs (Run, Tasks, Scheduler, Secret Manager, Artifact Registry, IAM Credentials, Resource Manager, STS) |
| `artifact.tf` | Artifact Registry Docker repo `sower` |
| `iam.tf` | Service accounts `sower-api` (runtime) and `github-deployer` (CI), plus their role bindings |
| `wif.tf` | Workload Identity Federation pool `github` + OIDC provider `github-oidc` for keyless GitHub Actions deploys, restricted to `DIodide/sower` |
| `secrets.tf` | Secret Manager secrets `database-url` (placeholder — set the real value yourself) and `ingest-api-key` (generated via `random_password`) |
| `tasks.tf` | Cloud Tasks queue `apply-queue` (1 dispatch/s, 2 concurrent, 5 retries with 10s–300s backoff) |
| `run.tf` | Cloud Run v2 service `sower-api` (hello placeholder image; CI owns the image via `ignore_changes`), public invoker binding |
| `scheduler.tf` | Cloud Scheduler jobs: `simplify-poll`, `discord-poll`, `deadline-alerts`, `weekly-digest`, `inbox-followups-poll` — each POSTs with the `x-api-key` header |
| `run-dashboard.tf` | Cloud Run v2 service `sower-dashboard` behind IAP (Google sign-in, allowlist from `dashboard_iap_members`) + its domain mapping |
| `compile.tf` | Cloud Run v2 service `sower-resume-compile` (LaTeX preview), invoked with an OIDC token by the api |
| `jobs.tf` | Cloud Run v2 jobs `sower-investigator` and `sower-resume-editor` |
| `cloudsql.tf` | Cloud SQL Postgres instance, database and user |
| `vault.tf` | GCS bucket for stored documents |

Not managed here: the GCS state bucket (created out-of-band, see below), the
application's container images (deployed by CI in the `sower` repo, which is
why the image is a placeholder under `ignore_changes`), and the Secret Manager
secrets holding third-party credentials (Discord, Gmail, GitHub, Claude), which
are created and filled by hand so their values never pass through Terraform.

## Deployment identity

Everything that names an *operator* rather than the infrastructure — the
accounts allowed through IAP, the domains, the Discord app and its channels —
is an input variable with no default. Values live in `terraform.tfvars`, which
is gitignored:

```sh
cp terraform.tfvars.example terraform.tfvars
$EDITOR terraform.tfvars
```

For this deployment the filled-in file is kept in Secret Manager, so a new
machine does not have to reconstruct it:

```sh
gcloud secrets versions access latest --secret=terraform-tfvars \
  --project sower-production > terraform.tfvars

# after editing it
gcloud secrets versions add terraform-tfvars --data-file=terraform.tfvars \
  --project sower-production
```

`terraform.tfvars.example` documents every field. Nothing in this repo should
identify a person; if you add a resource that needs to, add a variable for it.

## Bootstrap

One-time: create the state bucket (out-of-band, NOT managed by Terraform):

```sh
gcloud storage buckets create gs://sower-production-tfstate \
  --project sower-production \
  --location us-east1 \
  --uniform-bucket-level-access

gcloud storage buckets update gs://sower-production-tfstate --versioning
```

Then init/plan/apply using your gcloud credentials. The state is written by
Terraform 1.16, so use that or newer — an older CLI will refuse to read it:

```sh
export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)

terraform init
terraform plan
terraform apply
```

(`make init` / `make plan` / `make apply` wrap the same commands.)

After the first apply, set the real database URL (Cloud Run reads `latest`):

```sh
echo -n 'postgres://user:pass@host/db' | \
  gcloud secrets versions add database-url --data-file=-
```

Useful outputs:

```sh
terraform output service_url        # Cloud Run URL
terraform output wif_provider_name  # for google-github-actions/auth
terraform output deployer_sa_email  # for google-github-actions/auth
terraform output -raw ingest_api_key  # sensitive; the x-api-key value
```

## Roadmap

- **Caller authentication**: have Cloud Scheduler send an OIDC token
  (`oidc_token` block) to a dedicated caller service account holding
  `roles/run.invoker`, rather than a header the config has to carry.
- **Ingress**: restrict Cloud Run ingress once every caller is fronted.
- **Secret IAM**: per-secret accessor bindings instead of a project-wide
  `secretmanager.secretAccessor` grant.
- **CMEK**: customer-managed keys for the state bucket and the vault bucket.
