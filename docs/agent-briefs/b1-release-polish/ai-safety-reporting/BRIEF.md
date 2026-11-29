# ai-safety-reporting — Worker A

**Repository:** `Keshab1997/ai-teacher`
**Goal:** Wire Google Play Generative AI compliance controls (`AiReportFlagButton` / `AiOutputReportSheet` and `DomainDisclaimerBanner` from `smart_legal_consent_kit`, already in `pubspec.yaml`) across all AI-generated study outputs in EN + বাংলা, with full widget tests.

**Acceptance:**

1. `LessonMessageBubble` (`lib/widgets/lesson_message_bubble.dart`):
   - Add optional named parameters `LegalConsentController? legalController`, `LegalStrings? legalStrings`, and `String? promptText` while keeping all existing parameters backward-compatible so existing callers/tests compile without edits.
   - For non-error assistant messages (`message.role != AiMessageRole.user && !message.isError`), when `legalController != null` (or resolved via `TeacherScope` when present in context — guard safely with `dependOnInheritedWidgetOfExactType<TeacherScope>()` so standalone widget tests without `TeacherScope` never throw), render `AiReportFlagButton` in the message action `Wrap` alongside Copy and Speak, passing `responseText: message.text`, `promptText: promptText`, and localized `LegalStrings` (`const LegalStrings.bn()` vs `const LegalStrings()`).
2. `ExplainScreen` (`lib/screens/explain_screen.dart`):
   - Pass the active `legalController` (`_services.legalController`), localized `LegalStrings`, and preceding user question (when available) into `LessonMessageBubble`.
   - Show a compact `DomainDisclaimerBanner(domain: LegalDomain.aiGenerated, ...)` with localized EN / বাংলা copy reminding students that AI explanations can make mistakes and should be verified against their textbook/teacher.
3. `HomeworkScreen` (`lib/screens/homework_screen.dart`):
   - Where AI-generated homework feedback / review / long-answer suggestions or AI-generated MCQ explanation keys are displayed, include `DomainDisclaimerBanner(domain: LegalDomain.aiGenerated, ...)` and an `AiReportFlagButton` (guarded when `services.legalController != null`) so students can flag inaccurate or inappropriate AI homework output.
4. `StudyMemoryScreen` (`lib/screens/study_memory_screen.dart`):
   - When `_answer.isNotEmpty` in the explicit memory Q&A card, render `AiReportFlagButton` (when `services.legalController != null`) with `responseText: _answer`, `promptText: _input.text.trim()`, and localized `LegalStrings`, plus a subtle AI-generated disclaimer note.
5. `test/ai_safety_report_test.dart`:
   - Add focused widget tests verifying: (a) assistant `LessonMessageBubble` shows `AiReportFlagButton`, opens `AiOutputReportSheet`, submits a report into `LegalConsentController`, and user/error bubbles do not show the flag button; (b) standalone `LessonMessageBubble` without `TeacherScope` still renders cleanly; (c) বাংলা localization (`LegalStrings.bn()`) renders Bengali report UI; (d) `StudyMemoryScreen` / homework AI output exposes the report flag action when `legalController` is wired.

**Interface / exclusions:**
- Do NOT edit `pubspec.yaml`, `pubspec.lock`, `lib/main.dart`, `lib/services/teacher_services.dart`, or `lib/screens/settings_screen.dart`. `TeacherServices.legalController` already exists.
- Keep `preflight.py` 100% clean (no unused imports, private unused params, or `print`).

**Branch:** Create and push branch `agent/A/ai-safety-reporting` starting from exact `base_sha` `5e4609f4fce1e6c11a1e53049a4d237af6544340` (`origin/main`) — never push `main`.
**Scope and gate:** See [task.json](task.json). Edit ONLY its `allowed` paths. Run `python3 tool/preflight.py` (must report `0 issue(s)`). Do not run `flutter build`, `gradlew`, or dispatch CI.
**Deliver:** One commit with `task.json`'s exact commit message, `git push origin HEAD:refs/heads/agent/A/ai-safety-reporting`, then reply with the `AGENT A PUSHED` block.
**Skill method:** none
**Report:** worker chat
