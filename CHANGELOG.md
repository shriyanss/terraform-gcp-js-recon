# Changelog

## 1.0.1 — Unreleased

## 1.0.0 — 2026-07-10

Initial release.

- GCP Cloud Build trigger that runs JS Recon against any URL
- Optional GCS bucket for artifact storage
- Optional Cloud Scheduler job for automated scans
- Inputs mirroring the GitHub Action and GitLab CI component: `url`, `js_recon_version`, `break_on_map_files`, `break_on_vulnerabilities`, `vulnerability_severity`, `output_dir`
- Outputs: `cloudbuild_trigger_id`, `cloudbuild_trigger_name`, `gcs_bucket_name`, `gcs_bucket_url`, `service_account_email`
- Examples: `basic/` (on-demand) and `scheduled/` (daily cron)
