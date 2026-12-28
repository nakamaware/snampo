import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snampo/features/history/data/database/history_database.dart';
import 'package:snampo/features/history/data/history_photo_storage.dart';
import 'package:snampo/features/history/data/repository/history_repository.dart';
import 'package:snampo/features/history/data/streetview_storage.dart';
import 'package:snampo/features/mission/domain/entity/mission_progress_entity.dart';

import '../../../coop/domain/entity/coop_fixtures.dart';
import '../../../coop/presentation/coop_store_fakes.dart';

class _StreetViews extends StreetViewStorage {
  @override
  Future<String> saveBase64Image({
    required String historyId,
    required int sortOrder,
    required String imageBase64,
  }) async => 'streetview$sortOrder.jpg';
}

class _Photos extends HistoryPhotoStorage {
  @override
  Future<String?> copyUserPhoto({
    required String historyId,
    required int sortOrder,
    required String sourcePath,
  }) async => 'copied_$sourcePath';
}

void main() {
  group('HistoryRepository のソロの履歴', () {
    late HistoryRepository repository;

    setUp(() {
      final db = HistoryDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      repository = HistoryRepository(db, _StreetViews(), _Photos());
    });

    /// [photos] を撮って終えた履歴の、スポットごとの発見したか
    Future<List<bool>> clearedOf(List<String?> photos) async {
      await repository.insertHistory(
        id: 'h',
        mission: fourSpotMission,
        progress: MissionProgressEntity(
          startedAt: createdAt,
          checkpoints: [
            for (final photo in photos)
              photo == null ? null : CheckpointProgress(userPhotoPath: photo),
          ],
        ),
      );
      final history = await repository.getHistoryById('h');
      return [for (final spot in history!.spots) spot.isCleared];
    }

    test('撮っていないスポットは未発見にする', () async {
      expect(await clearedOf(['a.jpg', null, 'c.jpg', null]), [
        true,
        false,
        true,
        false,
      ]);
    });

    test('全部撮ったら、すべて発見にする', () async {
      expect(await clearedOf(['a.jpg', 'b.jpg', 'c.jpg', 'd.jpg']), [
        true,
        true,
        true,
        true,
      ]);
    });
  });
}
