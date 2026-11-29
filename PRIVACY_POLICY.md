# Privacy Policy — AI Teacher

**Last updated:** 2026-11-29

**AI Teacher** (`com.keshabstudios.aiteacher`) respects your privacy.

## Data We Collect
- By default, this app operates offline-first and stores user preferences (such as theme and language selection) locally on your device.
- The app fetches a read-only remote configuration file (`pulse.json`) solely to check for app updates, maintenance notices, and feature availability. No personal data is transmitted during this check.

## Third-Party Services & Optional Modules
- By default, core preferences, encrypted backups, and error diagnostics stay offline on your device.
- **AI / OCR Processing**: Text or images explicitly submitted by the user for AI analysis are sent over HTTPS solely to fulfill that request.
- **Google Play Billing**: Purchases and subscriptions are processed securely by Google Play.
- **Optional Cloud Account & Sync**: If you sign in to sync data across devices, you can permanently delete your cloud account and synced data anytime from inside Settings.

## Contact
If you have any questions about this Privacy Policy, please contact the developer via the project repository:
https://github.com/Keshab1997/ai-teacher

---

## AI Teacher — processed data

- **Camera / gallery images** you choose to scan are read on device for text and
  sent to our AI endpoint to produce an explanation. Images are not stored on our
  servers unless you save the page to Notes.
- **Microphone** is used only while you hold the voice-doubt button, and only to
  turn your question into text.
- **Account** (optional) is used to sync your saved pages across devices. You can
  delete it any time from Settings → Delete all my data.
- We store a daily usage counter so the free tier works; it contains no content.

## Student profile and app attendance

- When supplied in Profile, your name, class/grade, education board and subjects
  are stored in Supabase under your authenticated user ID. Guest sessions also
  have an authenticated ID; linking an account is needed for reliable recovery
  on another device. Changing to a different account does not transfer records.
- These learning details are sent to the AI with your page questions to adapt
  explanations. You can view and edit them in Profile. Attendance is not sent
  to the AI.
- On app entry or return to the foreground while online, one app-visit attendance
  record is stored per India Standard Time day. This is not proof of study time
  or school attendance. Offline visits are not backfilled.
- Row-level access controls restrict students to their own profile and attendance.
  Records are retained until account deletion; deleting the auth account also
  deletes its profile and attendance records.

## Explicitly saved lessons

- Opening a page or chatting does not automatically add it to study history.
  A lesson is saved only after the student selects **Save lesson** and confirms.
- The saved snapshot contains its title, subject, page number (when available),
  extracted page text, AI explanations and the successful user/assistant turns
  visible at the time of saving. Saving again updates the same snapshot.
- In a cloud-configured build these records belong to the current Supabase
  account and can be searched, read and individually deleted from Saved lessons.
  Opening a saved snapshot does not itself request a new AI response.
- Original PDF/photo files are not backed up by this feature. Unsaved later
  messages are not added unless the student saves again. AI processing and
  attendance/usage records remain separate from saved study history.
- Builds without cloud configuration save notes on the device only and say so.
  Existing device-only notes are not automatically uploaded to a new account.
