import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:snampo/core/domain/mission_session_kind.dart';
import 'package:snampo/core/presentation/confirm_dialog.dart';
import 'package:snampo/features/mission/presentation/store/persisted_mission_provider.dart';

/// 新しいソロのミッション [path] を開く
///
/// ソロの続きがあれば、その進捗と写真が消えることを確認してから開く。
Future<void> startSoloMission(
  BuildContext context,
  WidgetRef ref,
  String path,
) async {
  if (await _mayHaveSavedMission(ref)) {
    if (!context.mounted) return;
    final confirmed = await showConfirmDialog(
      context,
      title: '新しく始めますか?',
      content: '前回のソロの進捗と写真は消えます。',
      confirmLabel: '新しく始める',
    );
    if (!confirmed) return;
  }
  if (!context.mounted) return;
  await context.push(path);
}

Future<bool> _mayHaveSavedMission(WidgetRef ref) async {
  try {
    final saved = await ref.read(
      persistedMissionProvider(MissionSessionKind.solo).future,
    );
    return saved != null;
  } on Object {
    // 「続きなし」とみなすと、読めなかっただけの進捗を警告なしで消しうる
    return true;
  }
}
