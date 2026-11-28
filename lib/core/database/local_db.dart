// Required conditional export pattern (Android SQLite + Web Safe).
export 'local_db_web.dart'
    if (dart.library.io) 'local_db_mobile.dart';
