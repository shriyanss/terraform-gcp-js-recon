locals {
  bucket_name = var.gcs_bucket_name != "" ? var.gcs_bucket_name : "${var.trigger_name}-artifacts-${random_id.bucket_suffix[0].hex}"
}

resource "random_id" "bucket_suffix" {
  count       = var.create_gcs_bucket && var.gcs_bucket_name == "" ? 1 : 0
  byte_length = 4
}

# ─── GCS artifact bucket ──────────────────────────────────────────────────────

resource "google_storage_bucket" "artifacts" {
  count    = var.create_gcs_bucket ? 1 : 0
  name     = local.bucket_name
  project  = var.project
  location = var.region
  labels   = var.labels

  uniform_bucket_level_access = true

  versioning {
    enabled = false
  }
}

# ─── Service account for Cloud Build ──────────────────────────────────────────

resource "google_service_account" "cloudbuild" {
  project      = var.project
  account_id   = var.trigger_name
  display_name = "JS Recon Cloud Build"
}

resource "google_project_iam_member" "cloudbuild_logs" {
  project = var.project
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.cloudbuild.email}"
}

resource "google_project_iam_member" "cloudbuild_builder" {
  project = var.project
  role    = "roles/cloudbuild.builds.builder"
  member  = "serviceAccount:${google_service_account.cloudbuild.email}"
}

resource "google_storage_bucket_iam_member" "cloudbuild_sa" {
  count  = var.create_gcs_bucket ? 1 : 0
  bucket = google_storage_bucket.artifacts[0].name
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.cloudbuild.email}"
}

# ─── Cloud Build trigger ──────────────────────────────────────────────────────

resource "google_cloudbuild_trigger" "js_recon" {
  project         = var.project
  name            = var.trigger_name
  location        = var.region
  service_account = google_service_account.cloudbuild.id

  substitutions = {
    _JSR_URL            = var.url
    _JSR_VERSION        = var.js_recon_version
    _JSR_BREAK_ON_MAP   = tostring(var.break_on_map_files)
    _JSR_BREAK_ON_VULNS = tostring(var.break_on_vulnerabilities)
    _JSR_SEVERITY       = var.vulnerability_severity
    _JSR_OUTPUT_DIR     = var.output_dir
    _JSR_GCS_BUCKET     = var.create_gcs_bucket ? google_storage_bucket.artifacts[0].name : var.gcs_bucket_name
    _JSR_GCS_PREFIX     = var.gcs_artifact_prefix
  }

  build {
    timeout = "${var.build_timeout * 60}s"

    # Step 1: run JS Recon
    step {
      id         = "js-recon"
      name       = "ghcr.io/puppeteer/puppeteer:24.43.1"
      entrypoint = "bash"
      args = ["-c", <<-SCRIPT
        set -e
        npm config set prefix /home/pptruser/.npm-global
        export PATH="/home/pptruser/.npm-global/bin:$PATH"

        echo "[js-recon] Installing @shriyanss/js-recon@$$JSR_VERSION..."
        npm install -g "@shriyanss/js-recon@$$JSR_VERSION"
        INSTALLED_VERSION=$$(js-recon --version 2>/dev/null || echo "unknown")
        echo "[js-recon] Installed version: $$INSTALLED_VERSION"

        if [ -n "$$JSR_START_CMD" ]; then
          echo "[js-recon] Starting app with: $$JSR_START_CMD"
          cd "$${JSR_WORKING_DIR:-.}"
          eval "$$JSR_START_CMD" &
          cd -
          echo "[js-recon] Waiting for $$JSR_URL to be ready..."
          curl --silent --output /dev/null --retry 30 --retry-connrefused --retry-delay 2 --retry-max-time 120 "$$JSR_URL" || {
            echo "[js-recon] ERROR: Timed out waiting for $$JSR_URL"
            exit 1
          }
          echo "[js-recon] App is ready."
        fi

        echo "[js-recon] Running js-recon against $$JSR_URL..."
        js-recon run -u "$$JSR_URL" -o "/workspace/$$JSR_OUTPUT_DIR" --no-sandbox -y -k || {
          echo "[js-recon] ERROR: js-recon run failed."
          exit 1
        }
        echo "[js-recon] Scan complete."

        HOST_DIR=$$(echo "$$JSR_URL" | sed 's|https\?://||' | sed 's|[/?].*||' | tr ':' '_')
        mkdir -p "/workspace/$$JSR_OUTPUT_DIR/$$HOST_DIR"
        for f in analyze.json mapped.json mapped-openapi.json endpoints.json strings.json report.html report.db js-recon.db; do
          [ -f "$$f" ] && mv "$$f" "/workspace/$$JSR_OUTPUT_DIR/$$HOST_DIR/" 2>/dev/null || true
        done

        MAP_FILES=$$(find "/workspace/$$JSR_OUTPUT_DIR" -name "*.map" 2>/dev/null | head -50)
        if [ -n "$$MAP_FILES" ]; then
          echo "[js-recon] Source map files detected:"
          echo "$$MAP_FILES"
          if [ "$$JSR_BREAK_ON_MAP" = "true" ]; then
            echo "[js-recon] ERROR: Source map files are publicly accessible. Set break_on_map_files = false to suppress."
            exit 1
          fi
        fi

        ANALYZE_JSON=$$(find "/workspace/$$JSR_OUTPUT_DIR" -name "analyze.json" 2>/dev/null | head -1)
        if [ -n "$$ANALYZE_JSON" ] && [ "$$JSR_BREAK_ON_VULNS" = "true" ]; then
          node -e "
        const fs = require('fs');
        const RANK = {info: 0, low: 1, medium: 2, high: 3};
        let findings = [];
        try { findings = JSON.parse(fs.readFileSync(process.argv[1], 'utf8')); } catch {
          console.log('[js-recon] analyze.json is empty or invalid. Skipping.');
          process.exit(0);
        }
        if (!Array.isArray(findings) || findings.length === 0) {
          console.log('[js-recon] No findings in analyze.json.');
          process.exit(0);
        }
        const severity = process.argv[2];
        const threshold = RANK[severity] ?? 3;
        const matched = findings.filter(f => (RANK[f.severity?.toLowerCase()] ?? -1) >= threshold);
        if (matched.length === 0) {
          console.log('[js-recon] No findings at or above severity \"' + severity + '\".');
          process.exit(0);
        }
        console.log('[js-recon] ' + matched.length + ' finding(s) at or above severity \"' + severity + '\":\n');
        console.log('Rule'.padEnd(40) + ' ' + 'Severity'.padEnd(10) + ' Location');
        console.log('-'.repeat(80));
        for (const f of matched) {
          const rule = (f.ruleName || f.ruleId || 'unknown').substring(0, 39).padEnd(40);
          const sev  = (f.severity || '?').padEnd(10);
          const loc  = f.findingLocation || '';
          console.log(rule + ' ' + sev + ' ' + loc);
        }
        console.log('\n[js-recon] ERROR: ' + matched.length + ' vulnerability/vulnerabilities at severity \"' + severity + '\" or above.');
        process.exit(matched.length > 255 ? 255 : matched.length);
          " "$$ANALYZE_JSON" "$$JSR_SEVERITY" || exit 1
        fi
      SCRIPT
      ]
      env = [
        "JSR_URL=$_JSR_URL",
        "JSR_VERSION=$_JSR_VERSION",
        "JSR_BREAK_ON_MAP=$_JSR_BREAK_ON_MAP",
        "JSR_BREAK_ON_VULNS=$_JSR_BREAK_ON_VULNS",
        "JSR_SEVERITY=$_JSR_SEVERITY",
        "JSR_OUTPUT_DIR=$_JSR_OUTPUT_DIR",
        "PUPPETEER_SKIP_DOWNLOAD=true",
        "IS_DOCKER=true",
        "NODE_OPTIONS=--max-http-header-size=99999999",
        "PUPPETEER_CACHE_DIR=/home/pptruser/.cache/puppeteer",
      ]
    }

    # Step 2: upload artifacts to GCS
    step {
      id         = "upload"
      name       = "gcr.io/cloud-builders/gsutil"
      entrypoint = "bash"
      args       = ["-c", "[ -n \"$JSR_GCS_BUCKET\" ] && gsutil -m cp -r \"/workspace/$JSR_OUTPUT_DIR/.\" \"gs://$JSR_GCS_BUCKET/$JSR_GCS_PREFIX/\" && echo '[js-recon] Artifacts uploaded.' || echo '[js-recon] No GCS bucket configured, skipping upload.'"]
      env = [
        "JSR_OUTPUT_DIR=$_JSR_OUTPUT_DIR",
        "JSR_GCS_BUCKET=$_JSR_GCS_BUCKET",
        "JSR_GCS_PREFIX=$_JSR_GCS_PREFIX",
      ]
    }
  }
}

# ─── Optional Cloud Scheduler ─────────────────────────────────────────────────

resource "google_service_account" "scheduler" {
  count        = var.schedule != "" ? 1 : 0
  project      = var.project
  account_id   = "${var.trigger_name}-scheduler"
  display_name = "JS Recon Cloud Scheduler"
}

resource "google_project_iam_member" "scheduler_trigger" {
  count   = var.schedule != "" ? 1 : 0
  project = var.project
  role    = "roles/cloudbuild.builds.editor"
  member  = "serviceAccount:${google_service_account.scheduler[0].email}"
}

resource "google_cloud_scheduler_job" "js_recon" {
  count    = var.schedule != "" ? 1 : 0
  project  = var.project
  region   = var.region
  name     = "${var.trigger_name}-schedule"
  schedule = var.schedule

  http_target {
    http_method = "POST"
    uri         = "https://cloudbuild.googleapis.com/v1/projects/${var.project}/locations/${var.region}/triggers/${google_cloudbuild_trigger.js_recon.trigger_id}:run"

    oauth_token {
      service_account_email = google_service_account.scheduler[0].email
    }

    body = base64encode("{}")
  }
}
