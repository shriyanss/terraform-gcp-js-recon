provider "google" {
  project = var.project
  region  = "us-central1"
}

variable "project" {
  description = "GCP project ID"
  type        = string
}

module "js_recon" {
  source = "../../"

  project  = var.project
  url      = "https://example.com"
  schedule = "0 8 * * *"

  break_on_map_files       = true
  break_on_vulnerabilities = true
  vulnerability_severity   = "high"

  labels = {
    team = "security"
  }
}

output "cloudbuild_trigger_name" {
  value = module.js_recon.cloudbuild_trigger_name
}

output "gcs_bucket_name" {
  value = module.js_recon.gcs_bucket_name
}
