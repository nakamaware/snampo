import 'package:flutter/material.dart';
import 'package:snampo/core/presentation/confirm_dialog.dart';
import 'package:snampo/core/presentation/menu_item_label.dart';

/// ソロのミッション画面の右上に出すメニュー
class SoloMissionMenu extends StatelessWidget {
  /// [SoloMissionMenu] を作成する
  const SoloMissionMenu({
    required this.hasCapture,
    required this.onEnd,
    super.key,
  });

  /// 1 枚でも撮ったか (メニューを選んだ時点で確かめる)
  final bool Function() hasCapture;

  /// ゲームを終了すると決めたとき (null なら終了している途中で、選べない)
  final VoidCallback? onEnd;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<void>(
      tooltip: 'メニュー',
      enabled: onEnd != null,
      itemBuilder:
          (_) => [
            PopupMenuItem(
              onTap: () => _endWithConfirm(context),
              child: const MenuItemLabel(
                icon: Icons.flag_outlined,
                label: 'ゲーム終了',
              ),
            ),
          ],
    );
  }

  Future<void> _endWithConfirm(BuildContext context) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'ゲームを終了しますか?',
      content:
          hasCapture()
              ? '撮っていないスポットは未発見になります。'
              : 'まだ 1 枚も撮っていないので、履歴に残さずホームに戻ります。',
      confirmLabel: '終了する',
    );
    if (confirmed && context.mounted) onEnd?.call();
  }
}
