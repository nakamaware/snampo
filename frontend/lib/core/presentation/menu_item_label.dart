import 'package:flutter/material.dart';

/// メニューの項目 (アイコンと文言)
class MenuItemLabel extends StatelessWidget {
  /// [MenuItemLabel] を作成する
  const MenuItemLabel({required this.icon, required this.label, super.key});

  /// 文言の左に出すアイコン
  final IconData icon;

  /// 文言
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [Icon(icon, size: 20), const SizedBox(width: 12), Text(label)],
    );
  }
}
