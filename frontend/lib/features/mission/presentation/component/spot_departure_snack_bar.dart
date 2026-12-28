import 'package:flutter/material.dart';

/// 撮らずに [spotName] から離れたことを、画面の下に知らせる
///
/// 協力プレイの発見のお知らせなどが出ていたら、消さずに、そのあとに出す。
void showSpotDepartureSnackBar(
  BuildContext context, {
  required String spotName,
}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(
    SnackBar(
      content: Row(
        children: [
          const Icon(Icons.camera_alt_outlined, color: Colors.white),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '$spotName を見逃していませんか？\n少し戻ると見つかるかもしれません。',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
          ),
        ],
      ),
      backgroundColor: Colors.orange.shade800,
      duration: const Duration(seconds: 8),
      // ボタンを付けると閉じないのが既定なので、撮影ボタンを隠し続けないよう自動で閉じる
      persist: false,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      action: SnackBarAction(
        label: '閉じる',
        textColor: Colors.white,
        onPressed: messenger.hideCurrentSnackBar,
      ),
    ),
  );
}
