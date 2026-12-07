import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'backup.dart';

abstract interface class BackupSource {
  Future<Backup?> choose();
}

class DeviceBackupSource implements BackupSource {
  const DeviceBackupSource();

  static const _channel = MethodChannel('dev.vuse.vuse/backup');

  @override
  Future<Backup?> choose() async {
    final Uint8List? bytes;
    try {
      bytes = await _channel.invokeMethod<Uint8List>('pick', {
        'maxBytes': backupMaxBytes,
      });
    } on PlatformException catch (error) {
      throw BackupException(
        error.code == 'too_large'
            ? BackupProblem.tooLarge
            : BackupProblem.unreadable,
      );
    } on MissingPluginException {
      throw const BackupException(BackupProblem.unreadable);
    }
    if (bytes == null) return null;
    return compute(decodeBackup, bytes);
  }
}
