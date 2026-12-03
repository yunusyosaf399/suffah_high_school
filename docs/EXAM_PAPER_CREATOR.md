# Create Paper — manual only

Select a scheduled term examination's class and subject, enter time/language, optional formatted instructions, and date or skip. Add/edit questions manually. No AI, API credentials, uploads, cloud writes or draft files. The temporary question list clears after final PDF confirmation.

Urdu inputs and previews use the bundled SIL OFL Noto Nastaliq Urdu font, RTL alignment and increased line spacing. PDF Urdu paragraphs use Flutter's native OpenType text shaping rendered as high-resolution local image blocks. This avoids broken joining from basic Arabic PDF shaping; Urdu paragraphs in PDF are not searchable/selectable as text. Equations and Latin text use vector PDF widgets with bundled Noto Sans Math and existing Noto Sans. Font licenses are alongside the assets.

Mathematics subjects open a separate full-screen equation authoring wizard. The ribbon has structures, calculus, matrices, functions, Greek, operators, relations, sets and logic, geometry, arrows and other symbols. Search across all categories by name or symbol; enter parameters using dialogs, choose matrix dimensions (1–5 per side), assemble and preview equations, then insert them into the question, options or answer. The source editor is available for complex expressions. A shared bounded parser provides consistent math layout, not a complete TeX engine. Symbols outside the named catalog may be entered directly where supported by the font. Arbitrary diagram drawing and unrestricted TeX environments are not included.

Run flutter pub get, flutter analyze --no-fatal-infos, flutter test test/exam_paper_test.dart. Verify Urdu visual shaping and ribbon/PDF layout on Android and Windows before deployment.
