# Production backup and recovery procedure

The existing in-app JSON/CSV/Excel export and emulator-only create-only restore are unchanged. They are NOT a full production backup. The new operator CLI captures all Firestore collections through a managed export, Firebase Auth user export, and R2 object contents, verifies an inventory of SHA-256 checksums, and produces an age-encrypted archive. It never imports, deletes or overwrites live records. The three services are not a single atomic snapshot: use a maintenance window, stop writers/automation and verify that no in-flight jobs remain. Firestore managed exports and R2 reads may incur charges.

## Setup (owner-approved operator workstation only)

Install gcloud, Firebase CLI, rclone, age and Python 3. Use an encrypted disk/work directory, restricted local user account, MFA, a dedicated private GCS backup bucket with retention and access logging, and read-only R2 credentials configured as a named rclone remote. Use least privilege for Firestore export/GCS object creation and Auth export. Keep the age private key offline and separate from the archive. Never put credentials, user exports or decrypted backups in GitHub or Actions artifacts. Keep Firebase Auth password hash configuration separately in the protected recovery vault; Firebase may omit password hashes when permissions are insufficient. Validate hash availability without logging user data.

Example (replace placeholders with owner-approved targets):

```sh
python3 scripts/production_backup.py capture --bucket gs://YOUR-PRIVATE-BACKUP-BUCKET --r2-source schoolr2:YOUR-BUCKET --recipient age1YOUR_PUBLIC_RECIPIENT --output /encrypted-backup/suffah-2026-12-12.tar.age --work-dir /encrypted-work --confirm "BACK UP SUFFAH PRODUCTION"
```

The managed export remains in the private GCS bucket. The local bundle is encrypted; keep an independent encrypted copy and its reported ciphertext digest. Never use a public bucket. An empty R2 bucket is valid; a failed check is not. Object metadata/version history, Auth provider configuration, IAM, secrets, indexes, rules and Worker deployments require separately maintained configuration backups. Do not treat this as point-in-time recovery. Schedule via an approved local scheduler only after a successful manual capture and recovery drill; no schedule or cloud resources are created by this change.

## Recovery rehearsal (separate staging project and bucket)

1. Verify ciphertext digest, decrypt with age into a private encrypted work directory, inspect the archive and extract ONLY a trusted archive created by this tool (never extract an untrusted tar). Run `python3 scripts/production_backup.py verify-extracted /path/to/extracted`. A missing/modified/extra file fails verification.
2. Provision an isolated staging Firebase project and private bucket; block production notification, finance, and automation credentials. Upload the managed export tree to the staging GCS bucket, preserving its original directory and metadata filenames. Import with `gcloud firestore import gs://STAGING_BUCKET/EXPORT_DIRECTORY --project STAGING_PROJECT --database='(default)'` only after independently checking the target project and bucket. Never use the production project for a drill.
3. Review Firebase Auth export and original hash settings with the authorized administrator; use Firebase CLI auth:import in the isolated project with the correct hash parameters. Test owner login and linked accounts. Restore R2 objects via rclone copy into a new isolated bucket (not sync/delete); verify downloaded content hashes. Reconfigure private storage endpoints and authorized service accounts for staging.
4. Reconcile students/staff/enrollment, balances and ledger entries, attendance and marks, DMC serials, files and account relationships. Rebuild derived directory feeds while disabled, test rules and verify approved clients. Do not restore stale live feed heads as active. Do not start scheduled jobs until reconciliation.
5. Record signed approval, recovery point, duration and discrepancies. A production recovery needs a separately approved maintenance/cutover/rollback plan and fresh independent backup. No live import command is provided or automatically executed.

Tests: `cd scripts && python3 -m unittest test_production_backup.py`. Actual capture, password restoration and staged recovery require the operator's configured resources and a real drill.
