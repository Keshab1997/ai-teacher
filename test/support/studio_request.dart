import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_key_hub_client/ai_key_hub_client.dart';

/// What the chat studio actually sends the model for one turn, read back out
/// of the request the way the older page-chat fakes once read the arguments
/// of `chatAboutPage`: the question as the student typed it, the textbook
/// page riding along with it (its text or its photo), the subject line and
/// the linked prior-context block.
class StudioRequest {
  const StudioRequest({
    required this.prompt,
    this.pageText,
    this.image,
    this.subject,
    this.studentContext,
  });

  /// The on-screen question — without the page block the app appends for
  /// the model.
  final String prompt;

  /// The textbook page's text sent with the turn, when the page has text.
  final String? pageText;

  /// The page photo sent with the turn, when the page is a picture.
  final Uint8List? image;

  /// The `Subject: …` line of the system prompt, when a subject is set.
  final String? subject;

  /// The prior-study context the student linked in, when they did.
  final String? studentContext;
}

StudioRequest describeStudioRequest(List<AiMessage> messages) {
  AiMessage? lastUser;
  for (final m in messages.reversed) {
    if (m.role == 'user') {
      lastUser = m;
      break;
    }
  }
  var full = '';
  Uint8List? image;
  final parts = lastUser?.parts;
  if (parts != null) {
    for (final p in parts) {
      if (p.type == 'text') {
        full += p.text ?? '';
      } else if (p.imageUrl != null && p.imageUrl!.startsWith('data:')) {
        image =
            base64Decode(p.imageUrl!.substring(p.imageUrl!.indexOf(',') + 1));
      }
    }
  } else {
    full = lastUser?.content ?? '';
  }

  // "question\n\n--- TEXTBOOK PAGE (title) ---\n<instruction>\n\n<page>"
  var prompt = full;
  String? pageText;
  final marker = full.indexOf('--- TEXTBOOK PAGE');
  if (marker >= 0) {
    prompt = full.substring(0, marker).trim();
    final rest = full.substring(marker);
    final bodyStart = rest.indexOf('\n\n');
    var block = (bodyStart >= 0 ? rest.substring(bodyStart + 2) : '').trim();
    final nl = block.indexOf('\n');
    if (block.startsWith('[Textbook page') && nl > 0) {
      block = block.substring(nl + 1).trim();
    }
    pageText = block;
  }

  final system = messages.isNotEmpty && messages.first.role == 'system'
      ? messages.first.content ?? ''
      : '';
  String? subject;
  final sm = RegExp(r'^Subject: (.*)$', multiLine: true).firstMatch(system);
  if (sm != null) subject = sm.group(1)!.trim();
  String? studentContext;
  final ci = system.indexOf('CONTINUOUS STUDY CONTEXT');
  if (ci >= 0) {
    final end = system.indexOf('\nSubject:', ci);
    studentContext = system.substring(ci, end < 0 ? system.length : end).trim();
  }
  return StudioRequest(
    prompt: prompt,
    pageText: pageText,
    image: image,
    subject: subject,
    studentContext: studentContext,
  );
}

/// The studio streams; a fake answers in one piece.
Stream<AiStreamEvent> studioFakeStream(String answer) async* {
  yield AiStreamEvent(
    type: AiStreamEventType.delta,
    delta: answer,
    accumulatedText: answer,
  );
  yield AiStreamEvent(
    type: AiStreamEventType.done,
    accumulatedText: answer,
  );
}
