import 'package:flutter_test/flutter_test.dart';
import 'package:keywallet_multios/services/file_service.dart';

void main() {
  test('transfer modules and vault backups have distinct extensions', () {
    expect(FileService.isModuleFileName('Transfer.KWMODULE'), isTrue);
    expect(FileService.isModuleFileName('Transfer.kwmodule.txt'), isFalse);
    expect(FileService.isModuleFileName('Backup.kwvault'), isFalse);
    expect(FileService.isVaultFileName('Transfer.kwmodule'), isFalse);
  });

  test('recognizes portable KeyWallet vault filenames', () {
    expect(FileService.isVaultFileName('backup.kwvault'), isTrue);
    expect(FileService.isVaultFileName('BACKUP.KWVAULT'), isTrue);
    expect(FileService.isVaultFileName('id_ed25519'), isFalse);
    expect(FileService.isVaultFileName('vault.kwvault.txt'), isFalse);
  });
}
