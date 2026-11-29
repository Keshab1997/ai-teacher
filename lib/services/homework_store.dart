import 'dart:async';
import '../models/homework_task.dart';
import 'local_first_store.dart';

class HomeworkStore extends LocalFirstStore<HomeworkTask> {
  HomeworkStore({super.prefs, super.database, super.seeded, super.client})
      : super(
            table: 'homework_tasks',
            legacyKey: 'ai_teacher_homework_v1',
            decode: HomeworkTask.fromJson,
            encode: (r) => r.toJson());
  Future<void> Function(HomeworkTask)? onRecorded;
  @override
  Future<void> add(HomeworkTask record) async {
    final owner = ownerIdentity;
    await super.add(record);
    if (owner == ownerIdentity) {
      final observer = onRecorded;
      if (observer != null) unawaited(observer(record));
    }
  }
}
