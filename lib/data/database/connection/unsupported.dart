import 'package:drift/drift.dart';

QueryExecutor openConnection([String? hexKey]) => throw UnsupportedError(
  'Cannot create database connection for this platform',
);

Future<void> deleteDatabaseFiles() async {}
