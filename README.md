<p align="center"><img src="Sources/GeminiLite/Resources/ProviderIcons/google.png" width="100" alt="Gemini Lite icon"></p>

# Gemini Lite

A native macOS visual AI workspace built with SwiftUI and AppKit, powered by Gemini. Chat with AI, attach files or a codebase, and explore editable architecture diagrams in an embedded Excalidraw canvas.

This is an independent project, separate from the original Electron Codex Lite application. It is not affiliated with or endorsed by Google. Gemini branding belongs to Google LLC.

## Run

Requires macOS 14+ and a Swift 6 toolchain (Xcode).

```sh
git clone https://github.com/jaiminjariwala/Gemini-Lite.git
cd Gemini-Lite
npm ci --prefix ExcalidrawWeb
npm run build --prefix ExcalidrawWeb
swift test
./scripts/build-app.sh
open ".build/Gemini Lite.app"
```

Open `Package.swift` in Xcode to develop the app. The build script creates an
ad-hoc signed local `.app`, not a notarized distribution. Inter is bundled under its included open font license. No Electron runtime, browser distribution, or AI weights are bundled. The official Excalidraw editor and its fonts run locally in system WebKit. Its source package is isolated in `ExcalidrawWeb` and built into app resources.
The original native shell was about 2 MB; adding the local editor and fonts increases the bundle by roughly 22 MB. This is not a
memory benchmark or a feature-complete comparison with the Electron application.

## Cloud AI

Open **Cloud connection** in the bottom-left corner. Gemini is the default.
Enter your own Gemini API key from AI Studio and an available model ID. The
initial default is `gemini-2.5-flash`; it is editable because model availability
and quotas can change. No OpenAI service or key is required. Requests use Google's
chat-completions-compatible endpoint with `URLSession`, not an OpenAI SDK.

The key is saved in macOS Keychain by host. It is never bundled with the app or
written to the workspace file. Google AI Pro app subscriptions do not provide
unlimited API access; check your project's billing and eligible developer credits.

The user-facing connection sheet uses Gemini directly and lets you discover models available to your key, test the connection, and save the key in Keychain. Account login uses the existing hosted Go service internally; backend URL and managed-model controls are not shown in normal settings. The core transport retains compatible endpoint support for development, but the standard connection UI does not ask users to configure it.

Live provider calls require a valid user-configured credential. Transport tests
use a local URLProtocol stub and do not claim live Gemini verification.

## Codebase and canvas flow

1. Import a local project folder. A Git checkout honors Git's ignore rules for
   untracked files; ordinary folders use bounded enumeration and explicit folder
   exclusions. No project code is executed.
2. Review and select source files. Hidden files, common secret filenames,
   dependency/generated directories, private-key markers, external symlinks,
   binary files, and files over 24 KB are skipped. The snapshot is capped at
   100 files / 180 KB. This is bounded context, not an index of the full repository.
3. Nothing is uploaded during import. Pressing **Send** sends the selected source,
   current canvas JSON, and up to 16 recent text turns to the configured endpoint.
   Exclusions are not a complete secret scanner; review source before sharing.
4. Ask for a deployment diagram. The assistant returns an explanation and a
   validated graph, shown as an inline proposal in chat. Click the diagram card
   to open it in the workspace. Reopening the same card preserves canvas edits. A response never silently replaces edits made while waiting.
5. Drag nodes, rename services, edit responsibilities, add/remove services and
   connections, edit edge labels, undo/redo, zoom/pinch, pan, or fit the diagram.
   Use Excalidraw’s own shape, text, arrow, styling, library, undo, pan, and zoom tools. Change an EC2 label to AWS Lambda, then
   ask a follow-up: the request includes your edited graph, not just a screenshot.
6. Excalidraw scenes, including drawn shapes and added image files, are saved locally. The cloud follow-up receives element semantics (text, positions, shapes, and bindings), excluding embedded image bytes. Chats, canvas, and endpoint/model settings persist
   under `~/Library/Application Support/CodexLiteNative/workspace.json` (mode 0600).
   The importer does not persist source contents; reattach a project after reopening
   a chat. Model replies can contain source snippets and are stored as chat text.

The **Explore example** button loads a clearly labeled local example. For an
isolated UI preview without saving any changes:

```sh
open ".build/Gemini Lite.app" --args --preview
```

## Migration status

Implemented: native light/dark workspace and chat history, configurable Gemini /
compatible gateway requests, cancellation/errors, Keychain credentials, reviewed
folder import, source preview, the official embedded Excalidraw editor, proposal handling, local scene persistence, and edited-scene context for cloud follow-ups.

Not yet ported from Electron: browser tabs/automation, Monaco editor and file
writes, terminal, OAuth onboarding, attachments/screenshot capture, dictation,
model management, local memory, and rolling-ball / Dock animations. No deployment
commands are executed. The app has a bounded source snapshot rather than semantic
repository search. Cloud chat is complete-response, not token-streaming yet.

Eleven core tests cover graph validation and round trips, deletion cleanup, model
output decoding, edited canvas in requests, endpoint restrictions, import
exclusions/symlinks/Git ignores, and cloud success/error envelopes.

The chat rail defaults to 240 points wide. Its boundary has no drawn divider; a quarter-point divider separates chat from the workspace. Both panels have draggable resize handles. Drag toward
an outer edge to collapse a panel; use its toolbar toggle to reopen it. Expanded
widths are saved locally. With the workspace hidden, the chat and composer stay
centered in a column no wider than 560 points in all panel states. The sidebar uses AppKit's
behind-window sidebar material, so its blur reflects whatever is behind the app.


The Excalidraw editor is the official open-source `@excalidraw/excalidraw` package, not a recreation and not an iframe of excalidraw.com. It loads from the app bundle with networking restricted by a Content Security Policy. Opening/editing a scene does not upload it to Excalidraw. Pressing Send shares selected source and edited element semantics with your configured AI endpoint. Its PNG exports are used for the clickable inline chat cards. Provider credentials remain in Keychain / native networking.

## Attachments, dictation, and live connection checks

The composer keeps its existing thin rounded border. Attached files appear in removable chips above it. Click + to open the native file/folder picker, or drop files into the center/chat area or directly onto the text input. Project folders selected with + or dropped into chat appear as removable folder chips above the input. Opening a folder from Files does not create a composer chip. File selection remains available from the Files footer. The picker accepts every file type. Common images are converted to JPEG, text is detected by content, and PDF/Word/RTF/OpenDocument text is extracted. Pages/Numbers/Keynote documents are exported to a temporary PDF through the corresponding installed Apple app; macOS can ask for Automation permission. Existing open documents are left open, newly opened documents are closed without saving, and originals are not modified. Unknown binary formats, unreadable documents, and oversized files attach as clearly labeled references with metadata only; the model is explicitly told their contents were not read. Image-only PDFs still need OCR or visual-document support. Larger text is excerpted with an explicit truncation note. Limits: 6 files; 20 MB input per file for content extraction; larger files remain metadata-only references; 12 MB converted images and 100 KB text per message, 40 KB per document. Duplicate content is moved to the end rather than attached twice. Images are sent as multimodal input, PDF/source text as untrusted reference content. Files are sent only on Send; pending payloads stay in memory and saved messages retain only names/kinds/digests. Reattach original files for a later turn that needs them. Failed/canceled sends restore the draft and pending attachments.

Cloud connection now supports listing Gemini generation models and testing a small real request with the entered credential. Keys stay in Keychain. Google AI Pro/student subscription benefits do not replace API access; use the key project's available API quota and review billing independently. The app does not activate billing or promise unlimited free hosted inference.

The microphone uses Apple's SpeechTranscriber/SpeechAnalyzer on macOS 26+ with English (US) progressive transcription. macOS manages and may download speech assets on first use. Microphone permission is required; audio is not recorded to a persistent file or sent by this implementation to a third-party transcription API. Stop to finalize editable text before sending it. Older macOS versions show an availability message. Recognition quality and supported devices/locales depend on Apple's service; this is not a claim of universally best transcription accuracy.

General questions remain supported alongside developer work. The app has no current-weather/web lookup tool. It keeps conversation history and canvas files, but adds no cross-chat AI memory, ball animation, or Dock animation. The frosted sidebar uses behind-window system material and translucent outlined selected rows; exact blur depends on macOS accessibility settings and the background behind the app.

Credential loading is explicit: paste the key or choose Load saved credential in Cloud connection, then save. The active credential is cached only in process memory; it is never included in workspace JSON. Keychain reads/writes requested by the settings screen run off the UI thread so a macOS authorization dialog cannot block the main window.

Verification for this update: 14 core tests pass, the release build succeeds, and an independent native smoke check loaded real temporary text/PDF files and converted an image. On this development Mac SpeechTranscriber is available but its en-US assets are not installed, so microphone transcription still needs a first-use download and real microphone verification. Live Gemini access must be checked with the user-provided key using Test connection.

## Native account sign-in

The sidebar account control and Account menu open Google/GitHub sign-in. The Swift app reuses the Electron app's hosted Go account backend (default https://codex-lite-backend.onrender.com); the account sheet can change that public URL for development. OAuth runs in the default browser with server-side state/PKCE and a separate short-lived polling handoff. Google returns an app session; the GitHub provider token is exchanged immediately for an app session and is not retained by the native client. App sessions and identity metadata are stored in a separate Keychain service, never workspace JSON. Existing saved sessions are restored noninteractively in the background and verified with /v1/me; a rebuilt development binary may require signing in again if Keychain access cannot be restored silently. Cancellation ignores stale responses; local sign-out removes the saved account session. It does not revoke the provider's authorization remotely.

Account sign-in does not change the personal Gemini API connection, enable cloud chat synchronization, or grant model quota. The currently checked hosted backend has OAuth configured and reports AI routing unavailable; native direct Gemini remains the configured model route. Full user-provider authorization and account restoration across a real sign-in require a user browser completion.

UI follow-up: centered plain attachment button; top New chat uses the outlined glass row style; empty conversations are hidden from history; sidebar opacity restored to its prior setting. Attachment chips are narrower and use middle truncation. The composer grows to 180 points and follows the insertion point for typing and dictated text, including beyond that height. A real SwiftUI/AppKit smoke check verified the final line of a 60-line input is visible.

Latest UI cleanup removes the history heading and manual account-restore control. The + button opens the native file/folder chooser directly. Gemini settings hide backend/managed options; the API-key link uses a native arrow icon. Any-file import runs in the background with a reading indicator. Non-readable attachments remain visible with a clear content-availability notice.

Opening a folder from the right-hand Files panel loads it directly into the file browser without automatically showing Project Review. Source filtering and sending only on Send are unchanged.

The Files panel uses expandable, folder-first navigation with native file icons and a breadcrumb header. The read-only source viewer includes line numbers, monospaced indentation, and lightweight syntax coloring; it preserves the original source rather than rewriting or formatting files.

Chat history appears only after a user prompt is sent. Opening New chat, typing an unsent draft, importing files, or showing an example does not create a visible history row.

## Development status

Source project and local builds; no notarized public download is currently provided. The earlier native prototype storage and Keychain identifiers are retained for compatibility. The hosted account sign-in service currently reuses the existing authentication backend; AI requests go directly to Gemini.

## Diagram presentation

New proposals start with a small overview and explicit assumptions, then expand a chosen subsystem in follow-up conversation. Generated layouts use Dagre spacing and routed connections rather than trusting model coordinates. Recognized AWS products use bundled AWS architecture icons, with generic symbols for logical services. Select a component to read its purpose and tradeoff. Large graphs open at a readable zoom and can be panned; inline previews fit the full graph. Existing edited scenes retain their layout. The app currently uses light mode.
