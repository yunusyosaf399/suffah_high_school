# Firestore scale benchmark and activation gates

Benchmark run: https://github.com/yunusyosaf399/suffah_high_school/actions/runs/47637368530 (passed).
Synthetic fixture: 1,000 students, 100 staff, 20 classes, 60 months, 132,280 documents. Attendance is sampled monthly, not daily. Emulator measurements are not production billing or latency.

| Query | Documents | Milliseconds |
|---|---:|---:|
| Student directory | 1000 | 767 |
| Staff directory | 100 | 48 |
| Paid fees annual full scan | 10800 | 14112 |
| Paid fees first page | 50 | 1072 |
| Paid fees first two pages | 100 | 1471 |
| Outstanding fees | 6000 | 12098 |
| Outstanding salaries | 600 | 211 |
| Paid salaries first page | 50 | 62 |
| Sampled child attendance all time | 60 | 97 |
| First attendance page | 50 | 94 |
| Selected-year attendance | 12 | 84 |
| Monthly summaries | 12 | 32 |

Prioritize outstanding fee aggregates and paging without hiding debt; do not apply a limit to authoritative balances. Initial paid fee paging reduced returned matching documents by 99.54% and measured latency by 92.4%. These are single-run observations, not statistical guarantees.

## Atomic write migration
Trusted Cloudflare approval transactions now prepare directory shard, journal and head writes alongside source edits and existing domain projections. Development reset disables and marks existing heads dirty in the same commit as root deletion. The trusted Node mutation helper rejects dirty active heads, and staging reconciliation clears invalidation even if projected rows are unchanged.

Remaining activation blockers:
- Direct Flutter admission, student transfer/promotion, staff registration and editing, class management, and legacy migration/restore paths must be migrated to an authenticated trusted transaction preserving every domain invariant (counters, rosters, grants, history).
- Audit all Admin SDK and REST imports, reset and maintenance paths; ensure feed head and source cannot diverge.
- Exercise active protocol with real emulator transactions, concurrency, account checks, authorization and crash recovery. Mock tests alone are insufficient.
- Verify production indexes and the client feed read authorization before activation. Existing rules guard legacy client writes if a feed becomes active; do not enable it and break admissions.
- A head change per projected mutation can add three writes plus reads. Benchmark total cost and contention before adopting the protocol on the free tier.

Production activation is deliberately not included in this change.
