import 'package:flutter/material.dart';
import '../services/teacher_services.dart';

/// Logout is not account deletion. Keep ordinary logout non-destructive and
/// offer a separate exact-owner device purge with an unsynced-data warning.
Future<void> showAccountSignOut(BuildContext context) async {
  final services = TeacherScope.of(context);
  final session = services.supabase;
  if (session == null || session.userId == null || session.closingAccount) {
    return;
  }
  final owner = session.userId;
  final bn = services.isBangla;
  final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
            title: Text(bn ? 'সাইন আউট' : 'Sign out'),
            content: Text(bn
                ? 'সাধারণ sign-out করলে এই account-এর offline cache এই device-এ থাকবে, অন্য account-এ দেখা যাবে না। “Cache মুছে” বেছে নিলে unsynced পড়া, Homework ও Memory হারাবে। Cloud data মুছবে না। Guest account হলে আবার ফিরে পাওয়া নাও যেতে পারে।'
                : 'Ordinary sign-out keeps this account’s offline cache on this device, hidden from other accounts. Removing cache also discards unsynced lessons, homework and memory. Cloud data is not deleted. Guest accounts may not be recoverable.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(bn ? 'ফিরে যান' : 'Cancel')),
              TextButton(
                  onPressed: () => Navigator.pop(ctx, 'keep'),
                  child: Text(
                      bn ? 'Cache রেখে সাইন আউট' : 'Keep cache & sign out')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, 'purge'),
                  child: Text(bn ? 'Cache মুছে…' : 'Remove cache…'))
            ],
          ));
  if (!context.mounted || choice == null || owner != session.userId) return;
  if (choice == 'purge') {
    await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) =>
            AccountCleanupDialog(services: services, deleteCloud: false));
  } else {
    await session.signOut();
  }
  if (context.mounted && session.userId == null) {
    Navigator.of(context).popUntil((r) => r.isFirst);
  }
}

class AccountDataActions extends StatelessWidget {
  const AccountDataActions({super.key});
  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context), session = services.supabase;
    if (session == null) return const SizedBox.shrink();
    return ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final bn = services.isBangla;
          if (session.pendingCleanupOwner != null && !session.closingAccount) {
            return ListTile(
                leading: const Icon(Icons.cleaning_services_outlined),
                title: Text(bn
                    ? 'অসম্পূর্ণ device cleanup আবার করুন'
                    : 'Retry pending device cleanup'),
                subtitle: Text(bn
                    ? 'এটি cloud deletion নিশ্চিত করে না। প্রয়োজনে sign in করে আবার delete করুন।'
                    : 'This does not confirm cloud deletion. Sign in and retry account deletion if needed.'),
                onTap: () async {
                  try {
                    await services.recoverAccountCleanup();
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(bn
                              ? 'Cleanup হয়নি—আবার চেষ্টা করুন।'
                              : 'Cleanup failed. Please retry.')));
                    }
                  }
                });
          }
          if (session.cleanupRecoveryNotice) {
            return ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(bn
                    ? 'Device cleanup আবার সম্পন্ন হয়েছে'
                    : 'Device cleanup was recovered'),
                subtitle: Text(bn
                    ? 'এটি cloud deletion-এর প্রমাণ নয়। আগে deletion নিশ্চিত না হলে sign in করে আবার চেষ্টা করুন।'
                    : 'This is not proof of cloud deletion. If deletion was not confirmed, sign in and retry.'),
                trailing: IconButton(
                    tooltip: bn ? 'বুঝেছি' : 'Dismiss',
                    icon: const Icon(Icons.close),
                    onPressed: session.dismissCleanupNotice));
          }
          if (session.userId == null) return const SizedBox.shrink();
          return Column(children: [
            ListTile(
                leading: const Icon(Icons.logout_rounded),
                title: Text(
                    bn ? 'Sign-out ও device cache' : 'Sign-out & device cache'),
                subtitle: Text(bn
                    ? 'Cloud account না মুছে cache রাখুন বা সরান'
                    : 'Keep or remove local cache without deleting the cloud account'),
                enabled: !session.closingAccount,
                onTap: () => showAccountSignOut(context)),
            ListTile(
                leading: Icon(Icons.person_remove_outlined,
                    color: Theme.of(context).colorScheme.error),
                title: Text(bn ? 'অ্যাকাউন্ট মুছুন' : 'Delete account'),
                subtitle: Text(bn
                    ? 'Cloud account ও তার study data স্থায়ীভাবে মুছবে'
                    : 'Permanently delete your cloud account and its study data'),
                enabled: !session.closingAccount,
                onTap: () async {
                  final deleted = await showDialog<bool>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => AccountCleanupDialog(
                          services: services, deleteCloud: true));
                  if (deleted == true && context.mounted) {
                    Navigator.of(context).popUntil((r) => r.isFirst);
                  }
                }),
          ]);
        });
  }
}

class AccountCleanupDialog extends StatefulWidget {
  const AccountCleanupDialog(
      {super.key, required this.services, required this.deleteCloud});
  final TeacherServices services;
  final bool deleteCloud;
  @override
  State<AccountCleanupDialog> createState() => _AccountCleanupDialogState();
}

class _AccountCleanupDialogState extends State<AccountCleanupDialog> {
  final _confirmation = TextEditingController();
  late final String? _owner = widget.services.supabase?.userId;
  bool _confirmedWarning = false, _busy = false;
  String? _error;
  @override
  void dispose() {
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    if (_busy ||
        _confirmation.text.trim() != 'DELETE' ||
        _owner != widget.services.supabase?.userId) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.services.closeAccount(deleteCloud: widget.deleteCloud);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = widget.services.isBangla
              ? 'সম্পূর্ণ হয়েছে নিশ্চিত করা যায়নি। Cloud request-এর উত্তর হারিয়ে গেলে deletion হয়ে থাকতেও পারে। Pending cleanup থাকলে retry করুন; নয়তো sign in করে আবার চেষ্টা করুন।'
              : 'Completion could not be confirmed. A lost server response may mean deletion already happened. Retry pending cleanup, or sign in and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bn = widget.services.isBangla;
    final delete = widget.deleteCloud;
    return PopScope(
        canPop: !_busy,
        child: AlertDialog(
          title: Text(delete
              ? (bn
                  ? 'অ্যাকাউন্ট স্থায়ীভাবে মুছবেন?'
                  : 'Permanently delete account?')
              : (bn
                  ? 'এই device-এর cache মুছবেন?'
                  : 'Remove this device’s cache?')),
          content: SingleChildScrollView(
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(widget.services.supabase?.email ??
                    (bn ? 'বর্তমান guest account' : 'Current guest account')),
                const SizedBox(height: 12),
                Text(delete
                    ? (bn
                        ? 'এই account, Profile, attendance, Saved lessons, Homework, automatic Memory ও usage/entitlement records মুছবে। এই device-এর সংশ্লিষ্ট cache ও unsynced outbox-ও হারাবে। অন্য account-এর data ও account-এ যুক্ত নয় এমন device-only পড়া মুছবে না।'
                        : 'Deletes this account, profile, attendance, saved lessons, homework, automatic memory and usage/entitlement records. Its cache and unsynced outbox on this device will also be lost. Other accounts and unlinked device-only records are not deleted.')
                    : (bn
                        ? 'শুধু এই account-এর device cache ও unsynced outbox মুছে sign out করবে। Cloud data ও অন্য account-এর data থাকবে।'
                        : 'Removes only this account’s device cache and unsynced outbox, then signs out. Cloud data and other accounts remain.')),
                const SizedBox(height: 12),
                Text(bn
                    ? 'Google Play subscription নিজে থেকে cancel হবে না—Google Play → Payments & subscriptions থেকে cancel করুন। Exported backup এবং অন্য device-এর offline copy আলাদাভাবে মুছতে হবে।'
                    : 'This does not cancel Google Play billing. Cancel in Google Play → Payments & subscriptions. Exported backups and offline copies on other devices must be removed separately.'),
                if (widget.services.hasUnsyncedAccountData)
                  Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                          bn
                              ? 'সতর্কতা: sync না হওয়া data আছে—এগুলি আর ফেরানো যাবে না।'
                              : 'Warning: unsynced data exists and cannot be recovered after removal.',
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error))),
                if (_confirmedWarning) ...[
                  const SizedBox(height: 16),
                  Text(bn
                      ? 'নিশ্চিত করতে DELETE লিখুন'
                      : 'Type DELETE to confirm'),
                  TextField(
                      key: const ValueKey('account-delete-confirmation'),
                      controller: _confirmation,
                      enabled: !_busy,
                      autocorrect: false,
                      onChanged: (_) => setState(() {})),
                ],
                if (_error != null)
                  Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error))),
                if (_busy)
                  const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: LinearProgressIndicator()),
              ])),
          actions: [
            TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context, false),
                child: Text(bn ? 'ফিরে যান' : 'Cancel')),
            FilledButton(
                onPressed: _busy
                    ? null
                    : (!_confirmedWarning
                        ? () => setState(() => _confirmedWarning = true)
                        : (_confirmation.text.trim() == 'DELETE'
                            ? _run
                            : null)),
                child: Text(!_confirmedWarning
                    ? (bn ? 'বুঝেছি, পরের ধাপ' : 'I understand, continue')
                    : (delete
                        ? (bn ? 'স্থায়ীভাবে মুছুন' : 'Delete permanently')
                        : (bn
                            ? 'Cache মুছে সাইন আউট'
                            : 'Remove cache & sign out'))))
          ],
        ));
  }
}
