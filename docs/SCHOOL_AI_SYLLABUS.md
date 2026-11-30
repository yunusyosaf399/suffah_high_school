# Gemini-powered PDF syllabus generation

The previous selectable-text-only Workers AI implementation has been replaced.
The existing school AI Worker uses Google's Gemini Developer API Files API
and document vision. Scanned books (image-only PDFs), text PDFs, Urdu/English,
tables and diagrams can be processed subject to the quality of the scan,
model capabilities, quota and file limits. This is AI-based document recognition,
not guaranteed error-free OCR.

## Owner setup — one-time API key

1. Create a Gemini API key at https://aistudio.google.com/api-keys.
2. In GitHub repository Settings → Secrets and variables → Actions, add
   a repository secret named GEMINI_API_KEY, containing your key.
3. Open Actions → Deploy school AI Worker → Run workflow on main.
   The workflow deploys the Worker with the key as a Cloudflare secret.
   Alternatively, add GEMINI_API_KEY directly under the existing Worker
   suffah-school-ai → Settings → Variables and Secrets.
4. The default server-side model is gemini-3.1-flash-lite (change GEMINI_MODEL
   in wrangler.toml if your Gemini project supports a different PDF-capable
   model with structured outputs). Never put your key into Flutter source,
   Firestore, GitHub commits, dart-defines or chat messages.

## Workflow

Open Syllabus & Planning → subject → Generate with AI from ebook.
Select the original PDF. The app checks the PDF header and file size only;
it never extracts text or requires a selectable text layer. Leave the optional
range blank for the entire book. The full PDF is sent even if a range is
selected, and Gemini is instructed to focus on that range. Files are limited to
50 MB (decimal) and Gemini's 1,000 page maximum; split larger books externally.
Select language and optional term, confirm provider transfer, then generate.
Review the returned chapter/topic, objective, PDF references and estimated
periods. Warnings about unreadable pages are shown. Existing topics remain,
exact duplicates are removed, and only selected topics are added to the
editable draft. Save draft or Publish syllabus as usual.

## Data protection

The Worker validates the Firebase token using Firestore, checks owner or
authorized principal status and actual academic context, then streams raw bytes
through a FixedLengthStream into Gemini's resumable Files upload. It does
not store the book or API key in Firestore, R2, KV or the application.
Gemini temporarily stores the uploaded file, and the Worker requests deletion
after success/failure when the file ID is known. Cleanup is best effort;
if interrupted, Gemini Files ordinarily expires after 48 hours. Cancellation
does not guarantee that provider inference or billing stops. Google's data
handling policy is separate from file expiry; unpaid API use may be used for
product improvement. Do not upload private student data or unauthorized books.
See https://ai.google.dev/gemini-api/terms.

Architecture context remains versioned in cloudflare/school-ai/src/architecture.js.
This is prompt grounding, not fine-tuning. AI receives subject, class, year,
terms and academic period context, not private school records. AI has no write
tools. Results are validated against the syllabus schema, limited to 100 topics,
with blank due dates. Physical PDF page numbers should be checked against the
book; the server cannot independently verify every model citation. It is not
guaranteed that every topic or page will be recognized.

## Deployment and testing

GitHub Actions uses existing Cloudflare API token/account secrets, plus
optional GEMINI_API_KEY secret. Existing Worker secrets may also be configured
directly in Cloudflare. No Firebase Blaze or new Firestore rules required.
Default Worker URL assumes blog-younas.workers.dev; override SCHOOL_AI_URL
with your trusted HTTPS Worker endpoint if needed. No client-side key.

Run npm test in cloudflare/school-ai and flutter test test/school_syllabus_ai_test.dart.
Check with a small scanned PDF before an entire book. Provider pricing/rate
limits apply; large PDFs may exhaust free quota, fail due to input/output limits,
or take longer than the five-minute application timeout. Use a smaller PDF if
necessary. The old v1 text-only endpoint returns an update-required response.

## Troubleshooting Gemini errors
The Worker reports whether an error occurred during upload initialization, upload, file processing or analysis, along with HTTP status and a bounded, redacted provider diagnostic. Invalid keys, unsupported request regions, quotas and schema errors are not automatically treated as corrupt PDFs. The resumable upload sends the known byte length; generation uses the Gemini responseSchema structured-output format. If the error persists after redeployment, report the displayed phase and error, without secrets or the textbook contents. No model fallback is attempted automatically, to avoid unexpected extra usage.
