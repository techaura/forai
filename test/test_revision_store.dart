import 'package:keywallet_multios/core/vault/revision_store.dart';
import 'package:keywallet_multios/core/vault/vault_repository.dart';

class TestRevisionStore implements RevisionStore {
  VaultStamp? active;
  final history = <String, VaultStamp>{};
  bool failWrites = false;

  @override
  Future<void> forgetActive() async {
    history.remove(active?.id);
    active = null;
  }

  @override
  Future<VaultStamp?> read([String? id]) async =>
      id == null ? active : history[id];

  @override
  Future<void> write(VaultStamp stamp, {bool history = false}) async {
    if (failWrites) throw const RevisionStoreException();
    if (history) {
      this.history[stamp.id] = stamp;
    } else {
      active = stamp;
    }
  }
}

Future<bool> unexpectedReview(
  VaultReview reason,
  int incoming,
  int? previous,
) => throw StateError('Unexpected review: $reason');
