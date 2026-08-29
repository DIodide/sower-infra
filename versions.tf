terraform {
  required_version = ">= 1.9"

  required_providers {
    google = {
      source = "hashicorp/google"
      # >= 6.36 for iap_enabled on google_cloud_run_v2_service (declarative IAP,
      # so terraform stops clobbering the flag on every apply).
      version = "~> 6.44"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  backend "gcs" {
    bucket = "sower-production-tfstate"
    prefix = "prod"
  }
}
