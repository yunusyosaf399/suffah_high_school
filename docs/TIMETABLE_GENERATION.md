# Weekly timetable generation

Syllabus & Planning → Weekly timetable → Generate timetable offers a local
automatic solver and AI-assisted generation through the existing owner AI vault.
Set working weekdays, start/end, period length, one optional common break and
weekly class-subject targets. Targets default to the active subject catalog.
Default hours are editable suggestions (Mon–Sat, 08:00–14:00, 40 minutes,
20-minute break at 11:00); they are not saved as school policy.

The local solver uses active class/subject/teacher assignments, tries alternate
balanced orderings, and checks class and teacher overlap. AI receives temporary
aliases, time slots and target counts only, and the same local validator rejects
unknown assignments, overlaps, invalid slots and excess periods. Owner must
unlock the vault and consent; the existing free-only and fallback settings
apply. Principals can use the local generator. Provider availability and quotas
may still prevent AI generation.

Existing periods are fixed and count toward targets. Drafts are not published
automatically. Users review and select generated rows. Existing Firestore
timetable revision locks are preserved; writes are one period at a time under
the existing rules. Concurrent changes stop publishing, and completed periods
remain saved; refresh before retrying. Partial schedules and unassigned subjects
are shown, not silently discarded. No timetable rules or Firebase functions
changed. This is a heuristic, not a guarantee of an optimal schedule.

The mobile assignment picker displays class/subject and employee name/number
on separate compact lines, with teacher/class filters on the administrator's
weekly timetable. Parent and teacher views keep existing data-access scopes.

## AI model selection, Friday and printing

The generation screen links to the existing owner AI settings, refreshes the
configured model list when returning, and shows why a model is blocked. A
generation attempt without an unlocked vault, eligible model or consent
shows a message instead of silently disabling the owner's action. This does
not bypass free-only mode, API usage limits or the owner-only vault.

Friday half-day is enabled by default with a suggested 12:00 end, adjustable
independently from normal closing time; Friday slots cannot extend past it.
Both algorithms use the same slots. Existing Friday periods are preserved
and flagged if they end after the selected limit.

Published rows can be exported using Print / Save PDF. The report uses the
existing school logo, school contact details supplied by the owner, A4
portrait, class sections, day/time/subject/teacher columns and Unicode fonts.
The current class/teacher filters are respected; export refreshes from the
server. Android uses its system print dialog; Windows uses the existing
native printer service. Both can save a PDF.

Teacher dashboard offers My weekly timetable, filtered by linked staff ID.
Each linked child's parent dashboard offers Weekly class timetable, using the
verified current-class grant and matching academic year or active year. No
client reads of other staff private records are added for parents; staff IDs
are displayed when names cannot be read. Existing syllabus permissions and
Firestore rules continue to apply. No new cloud backend is needed.
