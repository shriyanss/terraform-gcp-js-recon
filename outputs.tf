output "cloudbuild_trigger_id" {
  description = "ID of the Cloud Build trigger"
  value       = google_cloudbuild_trigger.js_recon.trigger_id
}

output "cloudbuild_trigger_name" {
  description = "Name of the Cloud Build trigger"
  value       = google_cloudbuild_trigger.js_recon.name
}

output "gcs_bucket_name" {
  description = "Name of the GCS bucket where JS Recon artifacts are stored"
  value       = var.create_gcs_bucket ? google_storage_bucket.artifacts[0].name : var.gcs_bucket_name
}

output "gcs_bucket_url" {
  description = "gs:// URL of the artifact bucket"
  value       = var.create_gcs_bucket ? google_storage_bucket.artifacts[0].url : "gs://${var.gcs_bucket_name}"
}

output "service_account_email" {
  description = "Email of the service account used by Cloud Build"
  value       = google_service_account.cloudbuild.email
}
