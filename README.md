<h1 align="center">JS Recon — Terraform GCP Module</h1>

<p align="center">
  Provision a GCP Cloud Build trigger that runs <a href="https://js-recon.io">JS Recon</a> against any URL.
  Surface exposed endpoints, client-side vulnerabilities, and leaked source maps automatically.
</p>

<p align="center">
  <a href="https://score.getplumber.io/github.com/js-recon/terraform-gcp-js-recon">
    <img src="https://score.getplumber.io/github.com/js-recon/terraform-gcp-js-recon.svg" alt="Plumber Score">
  </a>
</p>

---

## Quick start

```hcl
module "js_recon" {
  source  = "js-recon/js-recon/gcp"
  version = "~> 1.0"

  project = "my-gcp-project"
  url     = "https://example.com"
}
```

Apply, then trigger a scan:

```bash
gcloud builds triggers run js-recon --project=my-gcp-project --region=us-central1
```

---

## Scanning a localhost app

Override substitutions at trigger invocation time:

```bash
gcloud builds triggers run js-recon \
  --project=my-gcp-project \
  --region=us-central1 \
  --substitutions=_JSR_URL=http://localhost:3000,_JSR_START_CMD="npm start"
```

The build waits up to 120 seconds for the URL to respond before scanning.

---

## Inputs

| Name | Required | Default | Description |
|---|---|---|---|
| `project` | Yes | — | GCP project ID |
| `url` | Yes | — | Target URL to scan |
| `region` | No | `us-central1` | GCP region for the trigger and scheduler |
| `js_recon_version` | No | `latest` | JS Recon version (`latest`, `alpha`, `1.3.1-beta.1`, …) |
| `break_on_map_files` | No | `true` | Fail if `.map` source map files are detected |
| `break_on_vulnerabilities` | No | `true` | Fail if findings at or above the threshold are detected |
| `vulnerability_severity` | No | `high` | Minimum severity to fail on: `low`, `medium`, or `high` |
| `output_dir` | No | `js-recon-output` | Directory to save output files inside the build |
| `trigger_name` | No | `js-recon` | Name prefix for all GCP resources |
| `create_gcs_bucket` | No | `true` | Whether the module creates a GCS bucket for artifacts |
| `gcs_bucket_name` | No | _(auto-generated)_ | Explicit GCS bucket name |
| `gcs_artifact_prefix` | No | `js-recon-output` | GCS object prefix for uploaded artifacts |
| `schedule` | No | `""` | Cloud Scheduler cron expression (e.g. `0 8 * * *`). Empty = no schedule. |
| `build_timeout` | No | `30` | Maximum build duration in minutes |
| `labels` | No | `{}` | Labels applied to all GCP resources |

## Outputs

| Name | Description |
|---|---|
| `cloudbuild_trigger_id` | ID of the Cloud Build trigger |
| `cloudbuild_trigger_name` | Name of the Cloud Build trigger |
| `gcs_bucket_name` | Name of the GCS artifact bucket |
| `gcs_bucket_url` | `gs://` URL of the artifact bucket |
| `service_account_email` | Email of the Cloud Build service account |

---

## Output files

JS Recon writes the following files inside the output directory and uploads them to GCS:

| File | Description |
|---|---|
| `analyze.json` | All vulnerability findings |
| `mapped.json` | Parsed bundle structure |
| `mapped-openapi.json` | Extracted HTTP endpoints (OpenAPI format) |
| `endpoints.json` | Client-side routes |
| `strings.json` | Extracted strings, URLs, and secrets |
| `report.html` | Full HTML report |
| `js-recon.db` | SQLite database of all findings |

Artifacts are uploaded to `gs://<bucket>/<gcs_artifact_prefix>/` after every scan.

---

## Break conditions

### Source maps

```hcl
module "js_recon" {
  source  = "js-recon/js-recon/gcp"
  project = "my-gcp-project"
  url     = "https://example.com"

  break_on_map_files = true # default
}
```

To disable: `break_on_map_files = false`.

### Vulnerabilities

```hcl
module "js_recon" {
  source  = "js-recon/js-recon/gcp"
  project = "my-gcp-project"
  url     = "https://example.com"

  break_on_vulnerabilities = true
  vulnerability_severity   = "medium"
}
```

---

## Scheduled scans

```hcl
module "js_recon" {
  source  = "js-recon/js-recon/gcp"
  project = "my-gcp-project"
  url     = "https://example.com"

  schedule = "0 8 * * *"
}
```

Standard unix cron expressions are supported.

---

## Triggering a scan manually

```bash
# Run with default substitutions
gcloud builds triggers run js-recon \
  --project=my-gcp-project \
  --region=us-central1

# Override the target URL at run time
gcloud builds triggers run js-recon \
  --project=my-gcp-project \
  --region=us-central1 \
  --substitutions=_JSR_URL=https://other.example.com
```

---

## Examples

- [`examples/basic/`](examples/basic/) — minimal on-demand scan
- [`examples/scheduled/`](examples/scheduled/) — daily automated scan via Cloud Scheduler

---

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

---

## License

MIT — see [LICENSE](LICENSE).
