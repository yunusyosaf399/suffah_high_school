# Production backups to Google Drive

The preferred production path is Cloudflare Cron → private Cloud Run Job → private Google Drive. It does not require a running school PC or a separate Cloudflare backup bucket. Existing R2 school documents are read as a backup source. Firestore's managed export still requires a private Google Cloud Storage staging bucket; Drive cannot replace that API requirement. Configure a lifecycle rule on this **dedicated staging bucket only** (for example, delete temporary exports after 7 days once the owner accepts the recovery policy). No live data or Drive archives are deleted by the job.

## One-time owner / cloud administrator activation

1. In the existing Firebase project suffah-high-school, enable billing and the required Cloud Run, Cloud Build, Artifact Registry, Secret Manager, Firestore and Identity Toolkit APIs. Choose a region and a private managed-export staging bucket compatible with the Firestore database location. Confirm costs and data residency. Use a dedicated runtime service account, not the school owner identity or the notification service account. Grant only the Firestore export, staging object read, Firebase Auth export (including password hash configuration access), and status document read/write permissions needed by the job. Firestore managed exports also require the Firebase/Firestore service agent to have appropriate staging-bucket permissions. IAM for Firestore is database-level; this runtime identity must be protected as privileged. Test access and never grant production import or deletion privileges. The backup includes exported password hashes where permitted, not a plaintext password list. Separately safeguard the original Auth hash parameters for recovery.

2. Connect an authorized school-controlled Google account to rclone, using a private Drive folder dedicated to encrypted backups. Prefer a dedicated backup Google account rather than a personal account. On a trusted workstation use rclone config to create a remote named school-drive with type drive, OAuth authorization, and root_folder_id set to the private backup folder ID. Confirm the remote can create/read files inside that folder; a Drive OAuth scope must permit these operations. For a Workspace Shared Drive configure its drive ID too. Do not publicly share the folder or use a personal unrestricted OAuth token unnecessarily. A service account cannot normally use its own personal Drive storage quota; use a correctly authorized Shared Drive or school user OAuth. Keep OAuth refresh credentials private. A Google OAuth client in Testing can have expiring refresh tokens; use an appropriate production consent configuration. Make sure Drive storage quota is sufficient.

3. Create another rclone remote named school-read with type s3, configured for the existing Cloudflare R2 endpoint and a credential restricted to reading suffah-school-files. This is the **source** of student documents, not a backup destination. Put both remote configurations in a private rclone.conf file (mode 0600). Do not commit or paste the file or refresh token into chat. Store that file as the Secret Manager secret suffah-backup-rclone, and give only the runtime service account Secret Manager access to that secret. The job copies the mounted file into its private temporary workspace for token refresh. If OAuth authorization is revoked or rotated, replace the secret and run a manual test.

4. Generate an age key pair offline on a trusted recovery workstation. Keep the private key off the cloud runner and out of Drive/GitHub. Save only its age1... public recipient for deployment. Protect a second copy of the recovery key independently. The archive is useless without this private identity.

## Deploy the private Cloud Run job

The Dockerfile is scripts/backup-cloud/Dockerfile, built from the repository root. The following is a template for the administrator to run after creating the above resources. Substitute actual values, use the approved project and region, and never paste real secrets into the repository.

    PROJECT=suffah-high-school
    REGION=YOUR_APPROVED_REGION
    IMAGE="$REGION-docker.pkg.dev/$PROJECT/suffah-backup/drive-backup:release"
    RUNTIME_SA=YOUR_BACKUP_RUNTIME_SERVICE_ACCOUNT
    STAGING_BUCKET=gs://YOUR_PRIVATE_FIRESTORE_EXPORT_BUCKET
    AGE_RECIPIENT=age1YOUR_PUBLIC_RECIPIENT

    gcloud auth configure-docker "$REGION-docker.pkg.dev"
    docker build -f scripts/backup-cloud/Dockerfile -t "$IMAGE" .
    docker push "$IMAGE"
    gcloud run jobs deploy suffah-drive-backup --project="$PROJECT" --region="$REGION" --image="$IMAGE" --service-account="$RUNTIME_SA" --tasks=1 --parallelism=1 --max-retries=0 --task-timeout=7200s --cpu=2 --memory=8Gi --set-env-vars="BACKUP_ENABLED=true,BACKUP_EXPORT_BUCKET=$STAGING_BUCKET,BACKUP_AGE_RECIPIENT=$AGE_RECIPIENT,BACKUP_RCLONE_CONFIG=/secrets/rclone.conf" --set-secrets="/secrets/rclone.conf=suffah-backup-rclone:latest"

Create the Artifact Registry repository named suffah-backup beforehand. Use a private image, pin a tested image digest for production updates, and verify the job runtime permissions. Cloud Run's writable filesystem consumes memory; size the job for the total unencrypted export, R2 files and encrypted archive plus working overhead. The example 8 GiB is not an unlimited backup capacity. Do not enable the schedule until a successful test capture fits within the configured memory and timeout. The job refuses inconsistent before/after financial control totals, uses a Firestore lease to prevent overlapping captures, and records failed or verified status separately from the last successful archive. Abruptly killed jobs may appear interrupted until the three-hour lease expires. No automatic restore or plaintext archive publication is performed.

Test once manually:

    gcloud run jobs execute suffah-drive-backup --project="$PROJECT" --region="$REGION" --wait

Check Cloud Run logs and Drive privately. The job uploads an age-encrypted archive and a SHA-256 receipt, then reads both back to verify the uploaded bytes. Open the owner Backup & Export page, confirm the reported archive ID and digest, download it, and run the authenticated verification command from PRODUCTION_BACKUP_RECOVERY.md on a separate workstation. A verified upload is not a verified restore.

## Activate Cloudflare scheduling

Create a **separate** trigger service account in suffah-high-school and grant roles/run.invoker only on suffah-drive-backup. It must not have school data, Drive or storage permissions. Create a protected credential for this narrowly scoped trigger identity according to the organization's key policy. Set the GitHub repository Actions secret BACKUP_TRIGGER_SERVICE_ACCOUNT to its JSON credential, and repository variables BACKUP_RUN_REGION to the deployed region and BACKUP_ENABLED to true. Redeploy the existing Deploy school automation Worker workflow. These settings are passed to Cloudflare as encrypted Worker secrets; without them the cron and manual trigger are disabled. If service-account key creation is prohibited, use an approved workload federation alternative rather than weakening the policy. The scheduled cron is 30 21 * * * UTC (02:30 Pakistan time the next day). It starts the fixed Cloud Run job and does not stream private data through Cloudflare. The manual start endpoint is available only to the authenticated pinned owner, via the private service binding. Start acceptance means queued, not successfully completed.

In the application, Settings → Backup & Export displays scheduler configuration, latest job state, last verified archive size, SHA-256, and the private Drive file/folder links. Back up now starts the job; Refresh status reads the latest metadata. Download opens the authorized Drive account in the browser, where the archive can be saved locally. No recovery key or OAuth token is sent to the app. The ordinary JSON/Excel/CSV exports remain separate and are not complete encrypted recovery archives.

## Operations

Keep Drive retention and folder access under owner control. This version intentionally never deletes old Drive archives. Monitor storage quota, Cloud Run failed executions, Cloudflare cron failures and age of the last verified backup. The Firestore status document stores only job metadata, not actual school records. The legacy operator-host backup script remains available as an alternative, but do not enable two independent production schedules. Disable the older systemd timer if it was activated. Real Drive authorization, Cloud Run provisioning and a successful first live capture/recovery drill are mandatory before claiming production backups are operational.
