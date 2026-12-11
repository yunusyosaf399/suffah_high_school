# Owner school intelligence and appearance palettes

The owner dashboard now opens with active student count, today's recorded attendance, current-month bill collection and flagged categories. These are current indicators, independent of the existing detailed analytics period selector. The attention total counts categories, not people or mixed units. The three action rows open the existing authorized modules; no database writes or rule changes.

The six-month chart uses current live shared finance and attendance reports and up to five verified published historical monthly summaries. Historical gaps remain gaps; no automatic expensive historical attendance scans. Issued DMC averages use the issue date and recorded immutable percentage, limited to 3,000 documents; larger or failed reads show unavailable. The result is not a school-wide examination average. Verify published historical snapshot freshness and actual UI with the owner account. Refresh the full dashboard for cache invalidation; the card refresh reuses the existing short-lived report cache. The existing detailed reports remain available.

Settings > Appearance supports independent light and dark Material color palettes, including a preview and local persistence. System mode switches between the two selections. Existing fixed semantic colors (errors, success, warnings) and school print branding are intentionally unchanged. Legacy screens that specify fixed colors may still need a separate color audit.

Tests: flutter analyze --no-fatal-infos; flutter test test/appearance_settings_test.dart test/school_intelligence_dashboard_test.dart. Test portrait, landscape and Windows, switch palettes during navigation, restart, and verify missing data and access boundaries. No new dependencies.
