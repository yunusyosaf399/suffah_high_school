# Directory recovery and synchronization

The JSON export/recovery CLI is a create-only recovery aid, not a production point-in-time backup or full database replacement. It preserves existing destination records and restores missing records in small transactions. An interrupted restore can leave completed batches; rerun skips them. Review data intended for recovery, because a create-only import can intentionally restore previously deleted records.

## Isolated recovery only
From functions/ with dependencies installed and a loopback Firestore emulator running:
- Preview: `node restore_school_backup.js backup.json demo-suffah-sync`
- Apply: `node restore_school_backup.js backup.json demo-suffah-sync --apply`

Set FIRESTORE_EMULATOR_HOST to 127.0.0.1:8080. Live projects are refused. Never point a recovery tool at production or use the emulator with live credentials.

## Directory consistency
Source directory inserts (students, staff, classes) and affected existing feed invalidation commit together. The old head remains disabled, dirty and rebuildRequired. A subsequent trusted staging publication must read the authoritative source, rewrite all 16 shards, rotate generation and advance the revision floor. It must not enable the feed. Old checkpoint generations cannot be reused. Feed snapshots and journal records are derived data and cannot be restored from backup.

Offline devices cannot learn about a recovery until they reconnect; existing cached rows are not remotely erased by this CLI. Operational queries and authorization remain independent of downloaded directory projections. Production activation is not part of this recovery workflow.

## Scope limitations
JSON covers known Firestore documents, not Firebase Authentication credentials or Cloudflare R2 file contents. Export is paginated, not a transactionally consistent point-in-time snapshot. A create-only restore is not a full database rollback or deletion reconciliation. Production recovery needs a separately reviewed procedure, maintenance controls, verification of authentication and file storage, and a tested rebuild of all affected derived views. Grade policy and DMC paths are supported by the recovery allowlist. Do not copy stale derived synchronization journals into a recovered database.

The Directory recovery validation workflow runs backend and client checkpoint regression tests and an actual isolated Firestore emulator recovery test. It does not publish rules or modify live school data.
