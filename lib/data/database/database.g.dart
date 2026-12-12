// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'database.dart';

// ignore_for_file: type=lint
class $PasswordsTable extends Passwords
    with TableInfo<$PasswordsTable, Password> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PasswordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _encryptedTitleMeta = const VerificationMeta(
    'encryptedTitle',
  );
  @override
  late final GeneratedColumn<String> encryptedTitle = GeneratedColumn<String>(
    'encrypted_title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _encryptedUsernameMeta = const VerificationMeta(
    'encryptedUsername',
  );
  @override
  late final GeneratedColumn<String> encryptedUsername =
      GeneratedColumn<String>(
        'encrypted_username',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _encryptedPasswordMeta = const VerificationMeta(
    'encryptedPassword',
  );
  @override
  late final GeneratedColumn<String> encryptedPassword =
      GeneratedColumn<String>(
        'encrypted_password',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _encryptedUrlMeta = const VerificationMeta(
    'encryptedUrl',
  );
  @override
  late final GeneratedColumn<String> encryptedUrl = GeneratedColumn<String>(
    'encrypted_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _encryptedNotesMeta = const VerificationMeta(
    'encryptedNotes',
  );
  @override
  late final GeneratedColumn<String> encryptedNotes = GeneratedColumn<String>(
    'encrypted_notes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<bool> isDeleted = GeneratedColumn<bool>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_deleted" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    type,
    encryptedTitle,
    encryptedUsername,
    encryptedPassword,
    encryptedUrl,
    encryptedNotes,
    createdAt,
    updatedAt,
    isDeleted,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'passwords';
  @override
  VerificationContext validateIntegrity(
    Insertable<Password> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('encrypted_title')) {
      context.handle(
        _encryptedTitleMeta,
        encryptedTitle.isAcceptableOrUnknown(
          data['encrypted_title']!,
          _encryptedTitleMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_encryptedTitleMeta);
    }
    if (data.containsKey('encrypted_username')) {
      context.handle(
        _encryptedUsernameMeta,
        encryptedUsername.isAcceptableOrUnknown(
          data['encrypted_username']!,
          _encryptedUsernameMeta,
        ),
      );
    }
    if (data.containsKey('encrypted_password')) {
      context.handle(
        _encryptedPasswordMeta,
        encryptedPassword.isAcceptableOrUnknown(
          data['encrypted_password']!,
          _encryptedPasswordMeta,
        ),
      );
    }
    if (data.containsKey('encrypted_url')) {
      context.handle(
        _encryptedUrlMeta,
        encryptedUrl.isAcceptableOrUnknown(
          data['encrypted_url']!,
          _encryptedUrlMeta,
        ),
      );
    }
    if (data.containsKey('encrypted_notes')) {
      context.handle(
        _encryptedNotesMeta,
        encryptedNotes.isAcceptableOrUnknown(
          data['encrypted_notes']!,
          _encryptedNotesMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Password map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Password(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      encryptedTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encrypted_title'],
      )!,
      encryptedUsername: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encrypted_username'],
      ),
      encryptedPassword: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encrypted_password'],
      ),
      encryptedUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encrypted_url'],
      ),
      encryptedNotes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encrypted_notes'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_deleted'],
      )!,
    );
  }

  @override
  $PasswordsTable createAlias(String alias) {
    return $PasswordsTable(attachedDatabase, alias);
  }
}

class Password extends DataClass implements Insertable<Password> {
  final String id;
  final String type;
  final String encryptedTitle;
  final String? encryptedUsername;
  final String? encryptedPassword;
  final String? encryptedUrl;
  final String? encryptedNotes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;
  const Password({
    required this.id,
    required this.type,
    required this.encryptedTitle,
    this.encryptedUsername,
    this.encryptedPassword,
    this.encryptedUrl,
    this.encryptedNotes,
    required this.createdAt,
    required this.updatedAt,
    required this.isDeleted,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['type'] = Variable<String>(type);
    map['encrypted_title'] = Variable<String>(encryptedTitle);
    if (!nullToAbsent || encryptedUsername != null) {
      map['encrypted_username'] = Variable<String>(encryptedUsername);
    }
    if (!nullToAbsent || encryptedPassword != null) {
      map['encrypted_password'] = Variable<String>(encryptedPassword);
    }
    if (!nullToAbsent || encryptedUrl != null) {
      map['encrypted_url'] = Variable<String>(encryptedUrl);
    }
    if (!nullToAbsent || encryptedNotes != null) {
      map['encrypted_notes'] = Variable<String>(encryptedNotes);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    map['is_deleted'] = Variable<bool>(isDeleted);
    return map;
  }

  PasswordsCompanion toCompanion(bool nullToAbsent) {
    return PasswordsCompanion(
      id: Value(id),
      type: Value(type),
      encryptedTitle: Value(encryptedTitle),
      encryptedUsername: encryptedUsername == null && nullToAbsent
          ? const Value.absent()
          : Value(encryptedUsername),
      encryptedPassword: encryptedPassword == null && nullToAbsent
          ? const Value.absent()
          : Value(encryptedPassword),
      encryptedUrl: encryptedUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(encryptedUrl),
      encryptedNotes: encryptedNotes == null && nullToAbsent
          ? const Value.absent()
          : Value(encryptedNotes),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      isDeleted: Value(isDeleted),
    );
  }

  factory Password.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Password(
      id: serializer.fromJson<String>(json['id']),
      type: serializer.fromJson<String>(json['type']),
      encryptedTitle: serializer.fromJson<String>(json['encryptedTitle']),
      encryptedUsername: serializer.fromJson<String?>(
        json['encryptedUsername'],
      ),
      encryptedPassword: serializer.fromJson<String?>(
        json['encryptedPassword'],
      ),
      encryptedUrl: serializer.fromJson<String?>(json['encryptedUrl']),
      encryptedNotes: serializer.fromJson<String?>(json['encryptedNotes']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      isDeleted: serializer.fromJson<bool>(json['isDeleted']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'type': serializer.toJson<String>(type),
      'encryptedTitle': serializer.toJson<String>(encryptedTitle),
      'encryptedUsername': serializer.toJson<String?>(encryptedUsername),
      'encryptedPassword': serializer.toJson<String?>(encryptedPassword),
      'encryptedUrl': serializer.toJson<String?>(encryptedUrl),
      'encryptedNotes': serializer.toJson<String?>(encryptedNotes),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'isDeleted': serializer.toJson<bool>(isDeleted),
    };
  }

  Password copyWith({
    String? id,
    String? type,
    String? encryptedTitle,
    Value<String?> encryptedUsername = const Value.absent(),
    Value<String?> encryptedPassword = const Value.absent(),
    Value<String?> encryptedUrl = const Value.absent(),
    Value<String?> encryptedNotes = const Value.absent(),
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isDeleted,
  }) => Password(
    id: id ?? this.id,
    type: type ?? this.type,
    encryptedTitle: encryptedTitle ?? this.encryptedTitle,
    encryptedUsername: encryptedUsername.present
        ? encryptedUsername.value
        : this.encryptedUsername,
    encryptedPassword: encryptedPassword.present
        ? encryptedPassword.value
        : this.encryptedPassword,
    encryptedUrl: encryptedUrl.present ? encryptedUrl.value : this.encryptedUrl,
    encryptedNotes: encryptedNotes.present
        ? encryptedNotes.value
        : this.encryptedNotes,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    isDeleted: isDeleted ?? this.isDeleted,
  );
  Password copyWithCompanion(PasswordsCompanion data) {
    return Password(
      id: data.id.present ? data.id.value : this.id,
      type: data.type.present ? data.type.value : this.type,
      encryptedTitle: data.encryptedTitle.present
          ? data.encryptedTitle.value
          : this.encryptedTitle,
      encryptedUsername: data.encryptedUsername.present
          ? data.encryptedUsername.value
          : this.encryptedUsername,
      encryptedPassword: data.encryptedPassword.present
          ? data.encryptedPassword.value
          : this.encryptedPassword,
      encryptedUrl: data.encryptedUrl.present
          ? data.encryptedUrl.value
          : this.encryptedUrl,
      encryptedNotes: data.encryptedNotes.present
          ? data.encryptedNotes.value
          : this.encryptedNotes,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Password(')
          ..write('id: $id, ')
          ..write('type: $type, ')
          ..write('encryptedTitle: $encryptedTitle, ')
          ..write('encryptedUsername: $encryptedUsername, ')
          ..write('encryptedPassword: $encryptedPassword, ')
          ..write('encryptedUrl: $encryptedUrl, ')
          ..write('encryptedNotes: $encryptedNotes, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('isDeleted: $isDeleted')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    type,
    encryptedTitle,
    encryptedUsername,
    encryptedPassword,
    encryptedUrl,
    encryptedNotes,
    createdAt,
    updatedAt,
    isDeleted,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Password &&
          other.id == this.id &&
          other.type == this.type &&
          other.encryptedTitle == this.encryptedTitle &&
          other.encryptedUsername == this.encryptedUsername &&
          other.encryptedPassword == this.encryptedPassword &&
          other.encryptedUrl == this.encryptedUrl &&
          other.encryptedNotes == this.encryptedNotes &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.isDeleted == this.isDeleted);
}

class PasswordsCompanion extends UpdateCompanion<Password> {
  final Value<String> id;
  final Value<String> type;
  final Value<String> encryptedTitle;
  final Value<String?> encryptedUsername;
  final Value<String?> encryptedPassword;
  final Value<String?> encryptedUrl;
  final Value<String?> encryptedNotes;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<bool> isDeleted;
  final Value<int> rowid;
  const PasswordsCompanion({
    this.id = const Value.absent(),
    this.type = const Value.absent(),
    this.encryptedTitle = const Value.absent(),
    this.encryptedUsername = const Value.absent(),
    this.encryptedPassword = const Value.absent(),
    this.encryptedUrl = const Value.absent(),
    this.encryptedNotes = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PasswordsCompanion.insert({
    required String id,
    required String type,
    required String encryptedTitle,
    this.encryptedUsername = const Value.absent(),
    this.encryptedPassword = const Value.absent(),
    this.encryptedUrl = const Value.absent(),
    this.encryptedNotes = const Value.absent(),
    required DateTime createdAt,
    required DateTime updatedAt,
    this.isDeleted = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       type = Value(type),
       encryptedTitle = Value(encryptedTitle),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<Password> custom({
    Expression<String>? id,
    Expression<String>? type,
    Expression<String>? encryptedTitle,
    Expression<String>? encryptedUsername,
    Expression<String>? encryptedPassword,
    Expression<String>? encryptedUrl,
    Expression<String>? encryptedNotes,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<bool>? isDeleted,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (type != null) 'type': type,
      if (encryptedTitle != null) 'encrypted_title': encryptedTitle,
      if (encryptedUsername != null) 'encrypted_username': encryptedUsername,
      if (encryptedPassword != null) 'encrypted_password': encryptedPassword,
      if (encryptedUrl != null) 'encrypted_url': encryptedUrl,
      if (encryptedNotes != null) 'encrypted_notes': encryptedNotes,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PasswordsCompanion copyWith({
    Value<String>? id,
    Value<String>? type,
    Value<String>? encryptedTitle,
    Value<String?>? encryptedUsername,
    Value<String?>? encryptedPassword,
    Value<String?>? encryptedUrl,
    Value<String?>? encryptedNotes,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<bool>? isDeleted,
    Value<int>? rowid,
  }) {
    return PasswordsCompanion(
      id: id ?? this.id,
      type: type ?? this.type,
      encryptedTitle: encryptedTitle ?? this.encryptedTitle,
      encryptedUsername: encryptedUsername ?? this.encryptedUsername,
      encryptedPassword: encryptedPassword ?? this.encryptedPassword,
      encryptedUrl: encryptedUrl ?? this.encryptedUrl,
      encryptedNotes: encryptedNotes ?? this.encryptedNotes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isDeleted: isDeleted ?? this.isDeleted,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (encryptedTitle.present) {
      map['encrypted_title'] = Variable<String>(encryptedTitle.value);
    }
    if (encryptedUsername.present) {
      map['encrypted_username'] = Variable<String>(encryptedUsername.value);
    }
    if (encryptedPassword.present) {
      map['encrypted_password'] = Variable<String>(encryptedPassword.value);
    }
    if (encryptedUrl.present) {
      map['encrypted_url'] = Variable<String>(encryptedUrl.value);
    }
    if (encryptedNotes.present) {
      map['encrypted_notes'] = Variable<String>(encryptedNotes.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<bool>(isDeleted.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PasswordsCompanion(')
          ..write('id: $id, ')
          ..write('type: $type, ')
          ..write('encryptedTitle: $encryptedTitle, ')
          ..write('encryptedUsername: $encryptedUsername, ')
          ..write('encryptedPassword: $encryptedPassword, ')
          ..write('encryptedUrl: $encryptedUrl, ')
          ..write('encryptedNotes: $encryptedNotes, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SecureNotesTable extends SecureNotes
    with TableInfo<$SecureNotesTable, SecureNote> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SecureNotesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _encryptedTitleMeta = const VerificationMeta(
    'encryptedTitle',
  );
  @override
  late final GeneratedColumn<String> encryptedTitle = GeneratedColumn<String>(
    'encrypted_title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _encryptedContentMeta = const VerificationMeta(
    'encryptedContent',
  );
  @override
  late final GeneratedColumn<String> encryptedContent = GeneratedColumn<String>(
    'encrypted_content',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<bool> isDeleted = GeneratedColumn<bool>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_deleted" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    encryptedTitle,
    encryptedContent,
    createdAt,
    updatedAt,
    isDeleted,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'secure_notes';
  @override
  VerificationContext validateIntegrity(
    Insertable<SecureNote> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('encrypted_title')) {
      context.handle(
        _encryptedTitleMeta,
        encryptedTitle.isAcceptableOrUnknown(
          data['encrypted_title']!,
          _encryptedTitleMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_encryptedTitleMeta);
    }
    if (data.containsKey('encrypted_content')) {
      context.handle(
        _encryptedContentMeta,
        encryptedContent.isAcceptableOrUnknown(
          data['encrypted_content']!,
          _encryptedContentMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_encryptedContentMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SecureNote map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SecureNote(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      encryptedTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encrypted_title'],
      )!,
      encryptedContent: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encrypted_content'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_deleted'],
      )!,
    );
  }

  @override
  $SecureNotesTable createAlias(String alias) {
    return $SecureNotesTable(attachedDatabase, alias);
  }
}

class SecureNote extends DataClass implements Insertable<SecureNote> {
  final String id;
  final String encryptedTitle;
  final String encryptedContent;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;
  const SecureNote({
    required this.id,
    required this.encryptedTitle,
    required this.encryptedContent,
    required this.createdAt,
    required this.updatedAt,
    required this.isDeleted,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['encrypted_title'] = Variable<String>(encryptedTitle);
    map['encrypted_content'] = Variable<String>(encryptedContent);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    map['is_deleted'] = Variable<bool>(isDeleted);
    return map;
  }

  SecureNotesCompanion toCompanion(bool nullToAbsent) {
    return SecureNotesCompanion(
      id: Value(id),
      encryptedTitle: Value(encryptedTitle),
      encryptedContent: Value(encryptedContent),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      isDeleted: Value(isDeleted),
    );
  }

  factory SecureNote.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SecureNote(
      id: serializer.fromJson<String>(json['id']),
      encryptedTitle: serializer.fromJson<String>(json['encryptedTitle']),
      encryptedContent: serializer.fromJson<String>(json['encryptedContent']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      isDeleted: serializer.fromJson<bool>(json['isDeleted']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'encryptedTitle': serializer.toJson<String>(encryptedTitle),
      'encryptedContent': serializer.toJson<String>(encryptedContent),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'isDeleted': serializer.toJson<bool>(isDeleted),
    };
  }

  SecureNote copyWith({
    String? id,
    String? encryptedTitle,
    String? encryptedContent,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isDeleted,
  }) => SecureNote(
    id: id ?? this.id,
    encryptedTitle: encryptedTitle ?? this.encryptedTitle,
    encryptedContent: encryptedContent ?? this.encryptedContent,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    isDeleted: isDeleted ?? this.isDeleted,
  );
  SecureNote copyWithCompanion(SecureNotesCompanion data) {
    return SecureNote(
      id: data.id.present ? data.id.value : this.id,
      encryptedTitle: data.encryptedTitle.present
          ? data.encryptedTitle.value
          : this.encryptedTitle,
      encryptedContent: data.encryptedContent.present
          ? data.encryptedContent.value
          : this.encryptedContent,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SecureNote(')
          ..write('id: $id, ')
          ..write('encryptedTitle: $encryptedTitle, ')
          ..write('encryptedContent: $encryptedContent, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('isDeleted: $isDeleted')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    encryptedTitle,
    encryptedContent,
    createdAt,
    updatedAt,
    isDeleted,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SecureNote &&
          other.id == this.id &&
          other.encryptedTitle == this.encryptedTitle &&
          other.encryptedContent == this.encryptedContent &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.isDeleted == this.isDeleted);
}

class SecureNotesCompanion extends UpdateCompanion<SecureNote> {
  final Value<String> id;
  final Value<String> encryptedTitle;
  final Value<String> encryptedContent;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<bool> isDeleted;
  final Value<int> rowid;
  const SecureNotesCompanion({
    this.id = const Value.absent(),
    this.encryptedTitle = const Value.absent(),
    this.encryptedContent = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SecureNotesCompanion.insert({
    required String id,
    required String encryptedTitle,
    required String encryptedContent,
    required DateTime createdAt,
    required DateTime updatedAt,
    this.isDeleted = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       encryptedTitle = Value(encryptedTitle),
       encryptedContent = Value(encryptedContent),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<SecureNote> custom({
    Expression<String>? id,
    Expression<String>? encryptedTitle,
    Expression<String>? encryptedContent,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<bool>? isDeleted,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (encryptedTitle != null) 'encrypted_title': encryptedTitle,
      if (encryptedContent != null) 'encrypted_content': encryptedContent,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SecureNotesCompanion copyWith({
    Value<String>? id,
    Value<String>? encryptedTitle,
    Value<String>? encryptedContent,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<bool>? isDeleted,
    Value<int>? rowid,
  }) {
    return SecureNotesCompanion(
      id: id ?? this.id,
      encryptedTitle: encryptedTitle ?? this.encryptedTitle,
      encryptedContent: encryptedContent ?? this.encryptedContent,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isDeleted: isDeleted ?? this.isDeleted,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (encryptedTitle.present) {
      map['encrypted_title'] = Variable<String>(encryptedTitle.value);
    }
    if (encryptedContent.present) {
      map['encrypted_content'] = Variable<String>(encryptedContent.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<bool>(isDeleted.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SecureNotesCompanion(')
          ..write('id: $id, ')
          ..write('encryptedTitle: $encryptedTitle, ')
          ..write('encryptedContent: $encryptedContent, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OfflineFilesTable extends OfflineFiles
    with TableInfo<$OfflineFilesTable, OfflineFile> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OfflineFilesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _systemTypeMeta = const VerificationMeta(
    'systemType',
  );
  @override
  late final GeneratedColumn<String> systemType = GeneratedColumn<String>(
    'system_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _localPathMeta = const VerificationMeta(
    'localPath',
  );
  @override
  late final GeneratedColumn<String> localPath = GeneratedColumn<String>(
    'local_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    systemType,
    localPath,
    name,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'offline_files';
  @override
  VerificationContext validateIntegrity(
    Insertable<OfflineFile> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('system_type')) {
      context.handle(
        _systemTypeMeta,
        systemType.isAcceptableOrUnknown(data['system_type']!, _systemTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_systemTypeMeta);
    }
    if (data.containsKey('local_path')) {
      context.handle(
        _localPathMeta,
        localPath.isAcceptableOrUnknown(data['local_path']!, _localPathMeta),
      );
    } else if (isInserting) {
      context.missing(_localPathMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  OfflineFile map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OfflineFile(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      systemType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}system_type'],
      )!,
      localPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}local_path'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $OfflineFilesTable createAlias(String alias) {
    return $OfflineFilesTable(attachedDatabase, alias);
  }
}

class OfflineFile extends DataClass implements Insertable<OfflineFile> {
  final String id;
  final String systemType;
  final String localPath;
  final String name;
  final DateTime createdAt;
  const OfflineFile({
    required this.id,
    required this.systemType,
    required this.localPath,
    required this.name,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['system_type'] = Variable<String>(systemType);
    map['local_path'] = Variable<String>(localPath);
    map['name'] = Variable<String>(name);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  OfflineFilesCompanion toCompanion(bool nullToAbsent) {
    return OfflineFilesCompanion(
      id: Value(id),
      systemType: Value(systemType),
      localPath: Value(localPath),
      name: Value(name),
      createdAt: Value(createdAt),
    );
  }

  factory OfflineFile.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OfflineFile(
      id: serializer.fromJson<String>(json['id']),
      systemType: serializer.fromJson<String>(json['systemType']),
      localPath: serializer.fromJson<String>(json['localPath']),
      name: serializer.fromJson<String>(json['name']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'systemType': serializer.toJson<String>(systemType),
      'localPath': serializer.toJson<String>(localPath),
      'name': serializer.toJson<String>(name),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  OfflineFile copyWith({
    String? id,
    String? systemType,
    String? localPath,
    String? name,
    DateTime? createdAt,
  }) => OfflineFile(
    id: id ?? this.id,
    systemType: systemType ?? this.systemType,
    localPath: localPath ?? this.localPath,
    name: name ?? this.name,
    createdAt: createdAt ?? this.createdAt,
  );
  OfflineFile copyWithCompanion(OfflineFilesCompanion data) {
    return OfflineFile(
      id: data.id.present ? data.id.value : this.id,
      systemType: data.systemType.present
          ? data.systemType.value
          : this.systemType,
      localPath: data.localPath.present ? data.localPath.value : this.localPath,
      name: data.name.present ? data.name.value : this.name,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OfflineFile(')
          ..write('id: $id, ')
          ..write('systemType: $systemType, ')
          ..write('localPath: $localPath, ')
          ..write('name: $name, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, systemType, localPath, name, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OfflineFile &&
          other.id == this.id &&
          other.systemType == this.systemType &&
          other.localPath == this.localPath &&
          other.name == this.name &&
          other.createdAt == this.createdAt);
}

class OfflineFilesCompanion extends UpdateCompanion<OfflineFile> {
  final Value<String> id;
  final Value<String> systemType;
  final Value<String> localPath;
  final Value<String> name;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const OfflineFilesCompanion({
    this.id = const Value.absent(),
    this.systemType = const Value.absent(),
    this.localPath = const Value.absent(),
    this.name = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OfflineFilesCompanion.insert({
    required String id,
    required String systemType,
    required String localPath,
    required String name,
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       systemType = Value(systemType),
       localPath = Value(localPath),
       name = Value(name);
  static Insertable<OfflineFile> custom({
    Expression<String>? id,
    Expression<String>? systemType,
    Expression<String>? localPath,
    Expression<String>? name,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (systemType != null) 'system_type': systemType,
      if (localPath != null) 'local_path': localPath,
      if (name != null) 'name': name,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OfflineFilesCompanion copyWith({
    Value<String>? id,
    Value<String>? systemType,
    Value<String>? localPath,
    Value<String>? name,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return OfflineFilesCompanion(
      id: id ?? this.id,
      systemType: systemType ?? this.systemType,
      localPath: localPath ?? this.localPath,
      name: name ?? this.name,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (systemType.present) {
      map['system_type'] = Variable<String>(systemType.value);
    }
    if (localPath.present) {
      map['local_path'] = Variable<String>(localPath.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OfflineFilesCompanion(')
          ..write('id: $id, ')
          ..write('systemType: $systemType, ')
          ..write('localPath: $localPath, ')
          ..write('name: $name, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PaymentCardsTable extends PaymentCards
    with TableInfo<$PaymentCardsTable, PaymentCard> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PaymentCardsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _encryptedTitleMeta = const VerificationMeta(
    'encryptedTitle',
  );
  @override
  late final GeneratedColumn<String> encryptedTitle = GeneratedColumn<String>(
    'encrypted_title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _encryptedCardholderNameMeta =
      const VerificationMeta('encryptedCardholderName');
  @override
  late final GeneratedColumn<String> encryptedCardholderName =
      GeneratedColumn<String>(
        'encrypted_cardholder_name',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _encryptedCardNumberMeta =
      const VerificationMeta('encryptedCardNumber');
  @override
  late final GeneratedColumn<String> encryptedCardNumber =
      GeneratedColumn<String>(
        'encrypted_card_number',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _encryptedExpiryDateMeta =
      const VerificationMeta('encryptedExpiryDate');
  @override
  late final GeneratedColumn<String> encryptedExpiryDate =
      GeneratedColumn<String>(
        'encrypted_expiry_date',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _encryptedCvvMeta = const VerificationMeta(
    'encryptedCvv',
  );
  @override
  late final GeneratedColumn<String> encryptedCvv = GeneratedColumn<String>(
    'encrypted_cvv',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _encryptedPinMeta = const VerificationMeta(
    'encryptedPin',
  );
  @override
  late final GeneratedColumn<String> encryptedPin = GeneratedColumn<String>(
    'encrypted_pin',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _encryptedNotesMeta = const VerificationMeta(
    'encryptedNotes',
  );
  @override
  late final GeneratedColumn<String> encryptedNotes = GeneratedColumn<String>(
    'encrypted_notes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<bool> isDeleted = GeneratedColumn<bool>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_deleted" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    encryptedTitle,
    encryptedCardholderName,
    encryptedCardNumber,
    encryptedExpiryDate,
    encryptedCvv,
    encryptedPin,
    encryptedNotes,
    createdAt,
    updatedAt,
    isDeleted,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'payment_cards';
  @override
  VerificationContext validateIntegrity(
    Insertable<PaymentCard> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('encrypted_title')) {
      context.handle(
        _encryptedTitleMeta,
        encryptedTitle.isAcceptableOrUnknown(
          data['encrypted_title']!,
          _encryptedTitleMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_encryptedTitleMeta);
    }
    if (data.containsKey('encrypted_cardholder_name')) {
      context.handle(
        _encryptedCardholderNameMeta,
        encryptedCardholderName.isAcceptableOrUnknown(
          data['encrypted_cardholder_name']!,
          _encryptedCardholderNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_encryptedCardholderNameMeta);
    }
    if (data.containsKey('encrypted_card_number')) {
      context.handle(
        _encryptedCardNumberMeta,
        encryptedCardNumber.isAcceptableOrUnknown(
          data['encrypted_card_number']!,
          _encryptedCardNumberMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_encryptedCardNumberMeta);
    }
    if (data.containsKey('encrypted_expiry_date')) {
      context.handle(
        _encryptedExpiryDateMeta,
        encryptedExpiryDate.isAcceptableOrUnknown(
          data['encrypted_expiry_date']!,
          _encryptedExpiryDateMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_encryptedExpiryDateMeta);
    }
    if (data.containsKey('encrypted_cvv')) {
      context.handle(
        _encryptedCvvMeta,
        encryptedCvv.isAcceptableOrUnknown(
          data['encrypted_cvv']!,
          _encryptedCvvMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_encryptedCvvMeta);
    }
    if (data.containsKey('encrypted_pin')) {
      context.handle(
        _encryptedPinMeta,
        encryptedPin.isAcceptableOrUnknown(
          data['encrypted_pin']!,
          _encryptedPinMeta,
        ),
      );
    }
    if (data.containsKey('encrypted_notes')) {
      context.handle(
        _encryptedNotesMeta,
        encryptedNotes.isAcceptableOrUnknown(
          data['encrypted_notes']!,
          _encryptedNotesMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PaymentCard map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PaymentCard(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      encryptedTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encrypted_title'],
      )!,
      encryptedCardholderName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encrypted_cardholder_name'],
      )!,
      encryptedCardNumber: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encrypted_card_number'],
      )!,
      encryptedExpiryDate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encrypted_expiry_date'],
      )!,
      encryptedCvv: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encrypted_cvv'],
      )!,
      encryptedPin: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encrypted_pin'],
      ),
      encryptedNotes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encrypted_notes'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_deleted'],
      )!,
    );
  }

  @override
  $PaymentCardsTable createAlias(String alias) {
    return $PaymentCardsTable(attachedDatabase, alias);
  }
}

class PaymentCard extends DataClass implements Insertable<PaymentCard> {
  final String id;
  final String encryptedTitle;
  final String encryptedCardholderName;
  final String encryptedCardNumber;
  final String encryptedExpiryDate;
  final String encryptedCvv;
  final String? encryptedPin;
  final String? encryptedNotes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;
  const PaymentCard({
    required this.id,
    required this.encryptedTitle,
    required this.encryptedCardholderName,
    required this.encryptedCardNumber,
    required this.encryptedExpiryDate,
    required this.encryptedCvv,
    this.encryptedPin,
    this.encryptedNotes,
    required this.createdAt,
    required this.updatedAt,
    required this.isDeleted,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['encrypted_title'] = Variable<String>(encryptedTitle);
    map['encrypted_cardholder_name'] = Variable<String>(
      encryptedCardholderName,
    );
    map['encrypted_card_number'] = Variable<String>(encryptedCardNumber);
    map['encrypted_expiry_date'] = Variable<String>(encryptedExpiryDate);
    map['encrypted_cvv'] = Variable<String>(encryptedCvv);
    if (!nullToAbsent || encryptedPin != null) {
      map['encrypted_pin'] = Variable<String>(encryptedPin);
    }
    if (!nullToAbsent || encryptedNotes != null) {
      map['encrypted_notes'] = Variable<String>(encryptedNotes);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    map['is_deleted'] = Variable<bool>(isDeleted);
    return map;
  }

  PaymentCardsCompanion toCompanion(bool nullToAbsent) {
    return PaymentCardsCompanion(
      id: Value(id),
      encryptedTitle: Value(encryptedTitle),
      encryptedCardholderName: Value(encryptedCardholderName),
      encryptedCardNumber: Value(encryptedCardNumber),
      encryptedExpiryDate: Value(encryptedExpiryDate),
      encryptedCvv: Value(encryptedCvv),
      encryptedPin: encryptedPin == null && nullToAbsent
          ? const Value.absent()
          : Value(encryptedPin),
      encryptedNotes: encryptedNotes == null && nullToAbsent
          ? const Value.absent()
          : Value(encryptedNotes),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      isDeleted: Value(isDeleted),
    );
  }

  factory PaymentCard.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PaymentCard(
      id: serializer.fromJson<String>(json['id']),
      encryptedTitle: serializer.fromJson<String>(json['encryptedTitle']),
      encryptedCardholderName: serializer.fromJson<String>(
        json['encryptedCardholderName'],
      ),
      encryptedCardNumber: serializer.fromJson<String>(
        json['encryptedCardNumber'],
      ),
      encryptedExpiryDate: serializer.fromJson<String>(
        json['encryptedExpiryDate'],
      ),
      encryptedCvv: serializer.fromJson<String>(json['encryptedCvv']),
      encryptedPin: serializer.fromJson<String?>(json['encryptedPin']),
      encryptedNotes: serializer.fromJson<String?>(json['encryptedNotes']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      isDeleted: serializer.fromJson<bool>(json['isDeleted']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'encryptedTitle': serializer.toJson<String>(encryptedTitle),
      'encryptedCardholderName': serializer.toJson<String>(
        encryptedCardholderName,
      ),
      'encryptedCardNumber': serializer.toJson<String>(encryptedCardNumber),
      'encryptedExpiryDate': serializer.toJson<String>(encryptedExpiryDate),
      'encryptedCvv': serializer.toJson<String>(encryptedCvv),
      'encryptedPin': serializer.toJson<String?>(encryptedPin),
      'encryptedNotes': serializer.toJson<String?>(encryptedNotes),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'isDeleted': serializer.toJson<bool>(isDeleted),
    };
  }

  PaymentCard copyWith({
    String? id,
    String? encryptedTitle,
    String? encryptedCardholderName,
    String? encryptedCardNumber,
    String? encryptedExpiryDate,
    String? encryptedCvv,
    Value<String?> encryptedPin = const Value.absent(),
    Value<String?> encryptedNotes = const Value.absent(),
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isDeleted,
  }) => PaymentCard(
    id: id ?? this.id,
    encryptedTitle: encryptedTitle ?? this.encryptedTitle,
    encryptedCardholderName:
        encryptedCardholderName ?? this.encryptedCardholderName,
    encryptedCardNumber: encryptedCardNumber ?? this.encryptedCardNumber,
    encryptedExpiryDate: encryptedExpiryDate ?? this.encryptedExpiryDate,
    encryptedCvv: encryptedCvv ?? this.encryptedCvv,
    encryptedPin: encryptedPin.present ? encryptedPin.value : this.encryptedPin,
    encryptedNotes: encryptedNotes.present
        ? encryptedNotes.value
        : this.encryptedNotes,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    isDeleted: isDeleted ?? this.isDeleted,
  );
  PaymentCard copyWithCompanion(PaymentCardsCompanion data) {
    return PaymentCard(
      id: data.id.present ? data.id.value : this.id,
      encryptedTitle: data.encryptedTitle.present
          ? data.encryptedTitle.value
          : this.encryptedTitle,
      encryptedCardholderName: data.encryptedCardholderName.present
          ? data.encryptedCardholderName.value
          : this.encryptedCardholderName,
      encryptedCardNumber: data.encryptedCardNumber.present
          ? data.encryptedCardNumber.value
          : this.encryptedCardNumber,
      encryptedExpiryDate: data.encryptedExpiryDate.present
          ? data.encryptedExpiryDate.value
          : this.encryptedExpiryDate,
      encryptedCvv: data.encryptedCvv.present
          ? data.encryptedCvv.value
          : this.encryptedCvv,
      encryptedPin: data.encryptedPin.present
          ? data.encryptedPin.value
          : this.encryptedPin,
      encryptedNotes: data.encryptedNotes.present
          ? data.encryptedNotes.value
          : this.encryptedNotes,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PaymentCard(')
          ..write('id: $id, ')
          ..write('encryptedTitle: $encryptedTitle, ')
          ..write('encryptedCardholderName: $encryptedCardholderName, ')
          ..write('encryptedCardNumber: $encryptedCardNumber, ')
          ..write('encryptedExpiryDate: $encryptedExpiryDate, ')
          ..write('encryptedCvv: $encryptedCvv, ')
          ..write('encryptedPin: $encryptedPin, ')
          ..write('encryptedNotes: $encryptedNotes, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('isDeleted: $isDeleted')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    encryptedTitle,
    encryptedCardholderName,
    encryptedCardNumber,
    encryptedExpiryDate,
    encryptedCvv,
    encryptedPin,
    encryptedNotes,
    createdAt,
    updatedAt,
    isDeleted,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PaymentCard &&
          other.id == this.id &&
          other.encryptedTitle == this.encryptedTitle &&
          other.encryptedCardholderName == this.encryptedCardholderName &&
          other.encryptedCardNumber == this.encryptedCardNumber &&
          other.encryptedExpiryDate == this.encryptedExpiryDate &&
          other.encryptedCvv == this.encryptedCvv &&
          other.encryptedPin == this.encryptedPin &&
          other.encryptedNotes == this.encryptedNotes &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.isDeleted == this.isDeleted);
}

class PaymentCardsCompanion extends UpdateCompanion<PaymentCard> {
  final Value<String> id;
  final Value<String> encryptedTitle;
  final Value<String> encryptedCardholderName;
  final Value<String> encryptedCardNumber;
  final Value<String> encryptedExpiryDate;
  final Value<String> encryptedCvv;
  final Value<String?> encryptedPin;
  final Value<String?> encryptedNotes;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<bool> isDeleted;
  final Value<int> rowid;
  const PaymentCardsCompanion({
    this.id = const Value.absent(),
    this.encryptedTitle = const Value.absent(),
    this.encryptedCardholderName = const Value.absent(),
    this.encryptedCardNumber = const Value.absent(),
    this.encryptedExpiryDate = const Value.absent(),
    this.encryptedCvv = const Value.absent(),
    this.encryptedPin = const Value.absent(),
    this.encryptedNotes = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PaymentCardsCompanion.insert({
    required String id,
    required String encryptedTitle,
    required String encryptedCardholderName,
    required String encryptedCardNumber,
    required String encryptedExpiryDate,
    required String encryptedCvv,
    this.encryptedPin = const Value.absent(),
    this.encryptedNotes = const Value.absent(),
    required DateTime createdAt,
    required DateTime updatedAt,
    this.isDeleted = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       encryptedTitle = Value(encryptedTitle),
       encryptedCardholderName = Value(encryptedCardholderName),
       encryptedCardNumber = Value(encryptedCardNumber),
       encryptedExpiryDate = Value(encryptedExpiryDate),
       encryptedCvv = Value(encryptedCvv),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<PaymentCard> custom({
    Expression<String>? id,
    Expression<String>? encryptedTitle,
    Expression<String>? encryptedCardholderName,
    Expression<String>? encryptedCardNumber,
    Expression<String>? encryptedExpiryDate,
    Expression<String>? encryptedCvv,
    Expression<String>? encryptedPin,
    Expression<String>? encryptedNotes,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<bool>? isDeleted,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (encryptedTitle != null) 'encrypted_title': encryptedTitle,
      if (encryptedCardholderName != null)
        'encrypted_cardholder_name': encryptedCardholderName,
      if (encryptedCardNumber != null)
        'encrypted_card_number': encryptedCardNumber,
      if (encryptedExpiryDate != null)
        'encrypted_expiry_date': encryptedExpiryDate,
      if (encryptedCvv != null) 'encrypted_cvv': encryptedCvv,
      if (encryptedPin != null) 'encrypted_pin': encryptedPin,
      if (encryptedNotes != null) 'encrypted_notes': encryptedNotes,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PaymentCardsCompanion copyWith({
    Value<String>? id,
    Value<String>? encryptedTitle,
    Value<String>? encryptedCardholderName,
    Value<String>? encryptedCardNumber,
    Value<String>? encryptedExpiryDate,
    Value<String>? encryptedCvv,
    Value<String?>? encryptedPin,
    Value<String?>? encryptedNotes,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<bool>? isDeleted,
    Value<int>? rowid,
  }) {
    return PaymentCardsCompanion(
      id: id ?? this.id,
      encryptedTitle: encryptedTitle ?? this.encryptedTitle,
      encryptedCardholderName:
          encryptedCardholderName ?? this.encryptedCardholderName,
      encryptedCardNumber: encryptedCardNumber ?? this.encryptedCardNumber,
      encryptedExpiryDate: encryptedExpiryDate ?? this.encryptedExpiryDate,
      encryptedCvv: encryptedCvv ?? this.encryptedCvv,
      encryptedPin: encryptedPin ?? this.encryptedPin,
      encryptedNotes: encryptedNotes ?? this.encryptedNotes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isDeleted: isDeleted ?? this.isDeleted,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (encryptedTitle.present) {
      map['encrypted_title'] = Variable<String>(encryptedTitle.value);
    }
    if (encryptedCardholderName.present) {
      map['encrypted_cardholder_name'] = Variable<String>(
        encryptedCardholderName.value,
      );
    }
    if (encryptedCardNumber.present) {
      map['encrypted_card_number'] = Variable<String>(
        encryptedCardNumber.value,
      );
    }
    if (encryptedExpiryDate.present) {
      map['encrypted_expiry_date'] = Variable<String>(
        encryptedExpiryDate.value,
      );
    }
    if (encryptedCvv.present) {
      map['encrypted_cvv'] = Variable<String>(encryptedCvv.value);
    }
    if (encryptedPin.present) {
      map['encrypted_pin'] = Variable<String>(encryptedPin.value);
    }
    if (encryptedNotes.present) {
      map['encrypted_notes'] = Variable<String>(encryptedNotes.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<bool>(isDeleted.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PaymentCardsCompanion(')
          ..write('id: $id, ')
          ..write('encryptedTitle: $encryptedTitle, ')
          ..write('encryptedCardholderName: $encryptedCardholderName, ')
          ..write('encryptedCardNumber: $encryptedCardNumber, ')
          ..write('encryptedExpiryDate: $encryptedExpiryDate, ')
          ..write('encryptedCvv: $encryptedCvv, ')
          ..write('encryptedPin: $encryptedPin, ')
          ..write('encryptedNotes: $encryptedNotes, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $PasswordsTable passwords = $PasswordsTable(this);
  late final $SecureNotesTable secureNotes = $SecureNotesTable(this);
  late final $OfflineFilesTable offlineFiles = $OfflineFilesTable(this);
  late final $PaymentCardsTable paymentCards = $PaymentCardsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    passwords,
    secureNotes,
    offlineFiles,
    paymentCards,
  ];
}

typedef $$PasswordsTableCreateCompanionBuilder =
    PasswordsCompanion Function({
      required String id,
      required String type,
      required String encryptedTitle,
      Value<String?> encryptedUsername,
      Value<String?> encryptedPassword,
      Value<String?> encryptedUrl,
      Value<String?> encryptedNotes,
      required DateTime createdAt,
      required DateTime updatedAt,
      Value<bool> isDeleted,
      Value<int> rowid,
    });
typedef $$PasswordsTableUpdateCompanionBuilder =
    PasswordsCompanion Function({
      Value<String> id,
      Value<String> type,
      Value<String> encryptedTitle,
      Value<String?> encryptedUsername,
      Value<String?> encryptedPassword,
      Value<String?> encryptedUrl,
      Value<String?> encryptedNotes,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<bool> isDeleted,
      Value<int> rowid,
    });

class $$PasswordsTableFilterComposer
    extends Composer<_$AppDatabase, $PasswordsTable> {
  $$PasswordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encryptedTitle => $composableBuilder(
    column: $table.encryptedTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encryptedUsername => $composableBuilder(
    column: $table.encryptedUsername,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encryptedPassword => $composableBuilder(
    column: $table.encryptedPassword,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encryptedUrl => $composableBuilder(
    column: $table.encryptedUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encryptedNotes => $composableBuilder(
    column: $table.encryptedNotes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PasswordsTableOrderingComposer
    extends Composer<_$AppDatabase, $PasswordsTable> {
  $$PasswordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encryptedTitle => $composableBuilder(
    column: $table.encryptedTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encryptedUsername => $composableBuilder(
    column: $table.encryptedUsername,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encryptedPassword => $composableBuilder(
    column: $table.encryptedPassword,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encryptedUrl => $composableBuilder(
    column: $table.encryptedUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encryptedNotes => $composableBuilder(
    column: $table.encryptedNotes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PasswordsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PasswordsTable> {
  $$PasswordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<String> get encryptedTitle => $composableBuilder(
    column: $table.encryptedTitle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get encryptedUsername => $composableBuilder(
    column: $table.encryptedUsername,
    builder: (column) => column,
  );

  GeneratedColumn<String> get encryptedPassword => $composableBuilder(
    column: $table.encryptedPassword,
    builder: (column) => column,
  );

  GeneratedColumn<String> get encryptedUrl => $composableBuilder(
    column: $table.encryptedUrl,
    builder: (column) => column,
  );

  GeneratedColumn<String> get encryptedNotes => $composableBuilder(
    column: $table.encryptedNotes,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<bool> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);
}

class $$PasswordsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PasswordsTable,
          Password,
          $$PasswordsTableFilterComposer,
          $$PasswordsTableOrderingComposer,
          $$PasswordsTableAnnotationComposer,
          $$PasswordsTableCreateCompanionBuilder,
          $$PasswordsTableUpdateCompanionBuilder,
          (Password, BaseReferences<_$AppDatabase, $PasswordsTable, Password>),
          Password,
          PrefetchHooks Function()
        > {
  $$PasswordsTableTableManager(_$AppDatabase db, $PasswordsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PasswordsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PasswordsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PasswordsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<String> encryptedTitle = const Value.absent(),
                Value<String?> encryptedUsername = const Value.absent(),
                Value<String?> encryptedPassword = const Value.absent(),
                Value<String?> encryptedUrl = const Value.absent(),
                Value<String?> encryptedNotes = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<bool> isDeleted = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PasswordsCompanion(
                id: id,
                type: type,
                encryptedTitle: encryptedTitle,
                encryptedUsername: encryptedUsername,
                encryptedPassword: encryptedPassword,
                encryptedUrl: encryptedUrl,
                encryptedNotes: encryptedNotes,
                createdAt: createdAt,
                updatedAt: updatedAt,
                isDeleted: isDeleted,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String type,
                required String encryptedTitle,
                Value<String?> encryptedUsername = const Value.absent(),
                Value<String?> encryptedPassword = const Value.absent(),
                Value<String?> encryptedUrl = const Value.absent(),
                Value<String?> encryptedNotes = const Value.absent(),
                required DateTime createdAt,
                required DateTime updatedAt,
                Value<bool> isDeleted = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PasswordsCompanion.insert(
                id: id,
                type: type,
                encryptedTitle: encryptedTitle,
                encryptedUsername: encryptedUsername,
                encryptedPassword: encryptedPassword,
                encryptedUrl: encryptedUrl,
                encryptedNotes: encryptedNotes,
                createdAt: createdAt,
                updatedAt: updatedAt,
                isDeleted: isDeleted,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PasswordsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PasswordsTable,
      Password,
      $$PasswordsTableFilterComposer,
      $$PasswordsTableOrderingComposer,
      $$PasswordsTableAnnotationComposer,
      $$PasswordsTableCreateCompanionBuilder,
      $$PasswordsTableUpdateCompanionBuilder,
      (Password, BaseReferences<_$AppDatabase, $PasswordsTable, Password>),
      Password,
      PrefetchHooks Function()
    >;
typedef $$SecureNotesTableCreateCompanionBuilder =
    SecureNotesCompanion Function({
      required String id,
      required String encryptedTitle,
      required String encryptedContent,
      required DateTime createdAt,
      required DateTime updatedAt,
      Value<bool> isDeleted,
      Value<int> rowid,
    });
typedef $$SecureNotesTableUpdateCompanionBuilder =
    SecureNotesCompanion Function({
      Value<String> id,
      Value<String> encryptedTitle,
      Value<String> encryptedContent,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<bool> isDeleted,
      Value<int> rowid,
    });

class $$SecureNotesTableFilterComposer
    extends Composer<_$AppDatabase, $SecureNotesTable> {
  $$SecureNotesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encryptedTitle => $composableBuilder(
    column: $table.encryptedTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encryptedContent => $composableBuilder(
    column: $table.encryptedContent,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SecureNotesTableOrderingComposer
    extends Composer<_$AppDatabase, $SecureNotesTable> {
  $$SecureNotesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encryptedTitle => $composableBuilder(
    column: $table.encryptedTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encryptedContent => $composableBuilder(
    column: $table.encryptedContent,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SecureNotesTableAnnotationComposer
    extends Composer<_$AppDatabase, $SecureNotesTable> {
  $$SecureNotesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get encryptedTitle => $composableBuilder(
    column: $table.encryptedTitle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get encryptedContent => $composableBuilder(
    column: $table.encryptedContent,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<bool> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);
}

class $$SecureNotesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SecureNotesTable,
          SecureNote,
          $$SecureNotesTableFilterComposer,
          $$SecureNotesTableOrderingComposer,
          $$SecureNotesTableAnnotationComposer,
          $$SecureNotesTableCreateCompanionBuilder,
          $$SecureNotesTableUpdateCompanionBuilder,
          (
            SecureNote,
            BaseReferences<_$AppDatabase, $SecureNotesTable, SecureNote>,
          ),
          SecureNote,
          PrefetchHooks Function()
        > {
  $$SecureNotesTableTableManager(_$AppDatabase db, $SecureNotesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SecureNotesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SecureNotesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SecureNotesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> encryptedTitle = const Value.absent(),
                Value<String> encryptedContent = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<bool> isDeleted = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SecureNotesCompanion(
                id: id,
                encryptedTitle: encryptedTitle,
                encryptedContent: encryptedContent,
                createdAt: createdAt,
                updatedAt: updatedAt,
                isDeleted: isDeleted,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String encryptedTitle,
                required String encryptedContent,
                required DateTime createdAt,
                required DateTime updatedAt,
                Value<bool> isDeleted = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SecureNotesCompanion.insert(
                id: id,
                encryptedTitle: encryptedTitle,
                encryptedContent: encryptedContent,
                createdAt: createdAt,
                updatedAt: updatedAt,
                isDeleted: isDeleted,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SecureNotesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SecureNotesTable,
      SecureNote,
      $$SecureNotesTableFilterComposer,
      $$SecureNotesTableOrderingComposer,
      $$SecureNotesTableAnnotationComposer,
      $$SecureNotesTableCreateCompanionBuilder,
      $$SecureNotesTableUpdateCompanionBuilder,
      (
        SecureNote,
        BaseReferences<_$AppDatabase, $SecureNotesTable, SecureNote>,
      ),
      SecureNote,
      PrefetchHooks Function()
    >;
typedef $$OfflineFilesTableCreateCompanionBuilder =
    OfflineFilesCompanion Function({
      required String id,
      required String systemType,
      required String localPath,
      required String name,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });
typedef $$OfflineFilesTableUpdateCompanionBuilder =
    OfflineFilesCompanion Function({
      Value<String> id,
      Value<String> systemType,
      Value<String> localPath,
      Value<String> name,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$OfflineFilesTableFilterComposer
    extends Composer<_$AppDatabase, $OfflineFilesTable> {
  $$OfflineFilesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get systemType => $composableBuilder(
    column: $table.systemType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get localPath => $composableBuilder(
    column: $table.localPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OfflineFilesTableOrderingComposer
    extends Composer<_$AppDatabase, $OfflineFilesTable> {
  $$OfflineFilesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get systemType => $composableBuilder(
    column: $table.systemType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get localPath => $composableBuilder(
    column: $table.localPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OfflineFilesTableAnnotationComposer
    extends Composer<_$AppDatabase, $OfflineFilesTable> {
  $$OfflineFilesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get systemType => $composableBuilder(
    column: $table.systemType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get localPath =>
      $composableBuilder(column: $table.localPath, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$OfflineFilesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $OfflineFilesTable,
          OfflineFile,
          $$OfflineFilesTableFilterComposer,
          $$OfflineFilesTableOrderingComposer,
          $$OfflineFilesTableAnnotationComposer,
          $$OfflineFilesTableCreateCompanionBuilder,
          $$OfflineFilesTableUpdateCompanionBuilder,
          (
            OfflineFile,
            BaseReferences<_$AppDatabase, $OfflineFilesTable, OfflineFile>,
          ),
          OfflineFile,
          PrefetchHooks Function()
        > {
  $$OfflineFilesTableTableManager(_$AppDatabase db, $OfflineFilesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OfflineFilesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OfflineFilesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OfflineFilesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> systemType = const Value.absent(),
                Value<String> localPath = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OfflineFilesCompanion(
                id: id,
                systemType: systemType,
                localPath: localPath,
                name: name,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String systemType,
                required String localPath,
                required String name,
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OfflineFilesCompanion.insert(
                id: id,
                systemType: systemType,
                localPath: localPath,
                name: name,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OfflineFilesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $OfflineFilesTable,
      OfflineFile,
      $$OfflineFilesTableFilterComposer,
      $$OfflineFilesTableOrderingComposer,
      $$OfflineFilesTableAnnotationComposer,
      $$OfflineFilesTableCreateCompanionBuilder,
      $$OfflineFilesTableUpdateCompanionBuilder,
      (
        OfflineFile,
        BaseReferences<_$AppDatabase, $OfflineFilesTable, OfflineFile>,
      ),
      OfflineFile,
      PrefetchHooks Function()
    >;
typedef $$PaymentCardsTableCreateCompanionBuilder =
    PaymentCardsCompanion Function({
      required String id,
      required String encryptedTitle,
      required String encryptedCardholderName,
      required String encryptedCardNumber,
      required String encryptedExpiryDate,
      required String encryptedCvv,
      Value<String?> encryptedPin,
      Value<String?> encryptedNotes,
      required DateTime createdAt,
      required DateTime updatedAt,
      Value<bool> isDeleted,
      Value<int> rowid,
    });
typedef $$PaymentCardsTableUpdateCompanionBuilder =
    PaymentCardsCompanion Function({
      Value<String> id,
      Value<String> encryptedTitle,
      Value<String> encryptedCardholderName,
      Value<String> encryptedCardNumber,
      Value<String> encryptedExpiryDate,
      Value<String> encryptedCvv,
      Value<String?> encryptedPin,
      Value<String?> encryptedNotes,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<bool> isDeleted,
      Value<int> rowid,
    });

class $$PaymentCardsTableFilterComposer
    extends Composer<_$AppDatabase, $PaymentCardsTable> {
  $$PaymentCardsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encryptedTitle => $composableBuilder(
    column: $table.encryptedTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encryptedCardholderName => $composableBuilder(
    column: $table.encryptedCardholderName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encryptedCardNumber => $composableBuilder(
    column: $table.encryptedCardNumber,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encryptedExpiryDate => $composableBuilder(
    column: $table.encryptedExpiryDate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encryptedCvv => $composableBuilder(
    column: $table.encryptedCvv,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encryptedPin => $composableBuilder(
    column: $table.encryptedPin,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encryptedNotes => $composableBuilder(
    column: $table.encryptedNotes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PaymentCardsTableOrderingComposer
    extends Composer<_$AppDatabase, $PaymentCardsTable> {
  $$PaymentCardsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encryptedTitle => $composableBuilder(
    column: $table.encryptedTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encryptedCardholderName => $composableBuilder(
    column: $table.encryptedCardholderName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encryptedCardNumber => $composableBuilder(
    column: $table.encryptedCardNumber,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encryptedExpiryDate => $composableBuilder(
    column: $table.encryptedExpiryDate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encryptedCvv => $composableBuilder(
    column: $table.encryptedCvv,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encryptedPin => $composableBuilder(
    column: $table.encryptedPin,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encryptedNotes => $composableBuilder(
    column: $table.encryptedNotes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PaymentCardsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PaymentCardsTable> {
  $$PaymentCardsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get encryptedTitle => $composableBuilder(
    column: $table.encryptedTitle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get encryptedCardholderName => $composableBuilder(
    column: $table.encryptedCardholderName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get encryptedCardNumber => $composableBuilder(
    column: $table.encryptedCardNumber,
    builder: (column) => column,
  );

  GeneratedColumn<String> get encryptedExpiryDate => $composableBuilder(
    column: $table.encryptedExpiryDate,
    builder: (column) => column,
  );

  GeneratedColumn<String> get encryptedCvv => $composableBuilder(
    column: $table.encryptedCvv,
    builder: (column) => column,
  );

  GeneratedColumn<String> get encryptedPin => $composableBuilder(
    column: $table.encryptedPin,
    builder: (column) => column,
  );

  GeneratedColumn<String> get encryptedNotes => $composableBuilder(
    column: $table.encryptedNotes,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<bool> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);
}

class $$PaymentCardsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PaymentCardsTable,
          PaymentCard,
          $$PaymentCardsTableFilterComposer,
          $$PaymentCardsTableOrderingComposer,
          $$PaymentCardsTableAnnotationComposer,
          $$PaymentCardsTableCreateCompanionBuilder,
          $$PaymentCardsTableUpdateCompanionBuilder,
          (
            PaymentCard,
            BaseReferences<_$AppDatabase, $PaymentCardsTable, PaymentCard>,
          ),
          PaymentCard,
          PrefetchHooks Function()
        > {
  $$PaymentCardsTableTableManager(_$AppDatabase db, $PaymentCardsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PaymentCardsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PaymentCardsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PaymentCardsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> encryptedTitle = const Value.absent(),
                Value<String> encryptedCardholderName = const Value.absent(),
                Value<String> encryptedCardNumber = const Value.absent(),
                Value<String> encryptedExpiryDate = const Value.absent(),
                Value<String> encryptedCvv = const Value.absent(),
                Value<String?> encryptedPin = const Value.absent(),
                Value<String?> encryptedNotes = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<bool> isDeleted = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PaymentCardsCompanion(
                id: id,
                encryptedTitle: encryptedTitle,
                encryptedCardholderName: encryptedCardholderName,
                encryptedCardNumber: encryptedCardNumber,
                encryptedExpiryDate: encryptedExpiryDate,
                encryptedCvv: encryptedCvv,
                encryptedPin: encryptedPin,
                encryptedNotes: encryptedNotes,
                createdAt: createdAt,
                updatedAt: updatedAt,
                isDeleted: isDeleted,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String encryptedTitle,
                required String encryptedCardholderName,
                required String encryptedCardNumber,
                required String encryptedExpiryDate,
                required String encryptedCvv,
                Value<String?> encryptedPin = const Value.absent(),
                Value<String?> encryptedNotes = const Value.absent(),
                required DateTime createdAt,
                required DateTime updatedAt,
                Value<bool> isDeleted = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PaymentCardsCompanion.insert(
                id: id,
                encryptedTitle: encryptedTitle,
                encryptedCardholderName: encryptedCardholderName,
                encryptedCardNumber: encryptedCardNumber,
                encryptedExpiryDate: encryptedExpiryDate,
                encryptedCvv: encryptedCvv,
                encryptedPin: encryptedPin,
                encryptedNotes: encryptedNotes,
                createdAt: createdAt,
                updatedAt: updatedAt,
                isDeleted: isDeleted,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PaymentCardsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PaymentCardsTable,
      PaymentCard,
      $$PaymentCardsTableFilterComposer,
      $$PaymentCardsTableOrderingComposer,
      $$PaymentCardsTableAnnotationComposer,
      $$PaymentCardsTableCreateCompanionBuilder,
      $$PaymentCardsTableUpdateCompanionBuilder,
      (
        PaymentCard,
        BaseReferences<_$AppDatabase, $PaymentCardsTable, PaymentCard>,
      ),
      PaymentCard,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$PasswordsTableTableManager get passwords =>
      $$PasswordsTableTableManager(_db, _db.passwords);
  $$SecureNotesTableTableManager get secureNotes =>
      $$SecureNotesTableTableManager(_db, _db.secureNotes);
  $$OfflineFilesTableTableManager get offlineFiles =>
      $$OfflineFilesTableTableManager(_db, _db.offlineFiles);
  $$PaymentCardsTableTableManager get paymentCards =>
      $$PaymentCardsTableTableManager(_db, _db.paymentCards);
}
