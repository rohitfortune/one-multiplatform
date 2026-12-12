import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecretKeyService {
  static const String _storageKey = 'vault_secret_key';
  static const String _crockfordAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  final FlutterSecureStorage _storage;
  final AesGcm _aesGcm = AesGcm.with256bits();

  SecretKeyService({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(resetOnError: true),
              mOptions: MacOsOptions(usesDataProtectionKeychain: false),
            );

  /// Generates 16 random cryptographically secure bytes (128 bits)
  Uint8List generateRandomSecretKeyBytes() {
    final random = Random.secure();
    final bytes = Uint8List(16);
    for (int i = 0; i < 16; i++) {
      bytes[i] = random.nextInt(256);
    }
    return bytes;
  }

  /// Encodes 16 bytes into a formatted Crockford's Base32 string (4 blocks of 4 chars: e.g. A3K9-7M2P-98TX-44BC)
  String encodeToCrockford(Uint8List bytes) {
    if (bytes.length != 16) {
      throw ArgumentError('Secret Key must be exactly 16 bytes (128 bits).');
    }

    // Convert 128 bits into a BigInt
    BigInt value = BigInt.zero;
    for (final b in bytes) {
      value = (value << 8) | BigInt.from(b);
    }

    // 128 bits / 5 bits per char = ~26 chars
    final buffer = StringBuffer();
    final mask = BigInt.from(0x1F); // 5 bits

    for (int i = 0; i < 26; i++) {
      final index = (value & mask).toInt();
      buffer.write(_crockfordAlphabet[index]);
      value = value >> 5;
    }

    final rawString = buffer.toString().split('').reversed.join();

    // Group into 4-char blocks separated by hyphens (e.g. A3K9-7M2P-98TX-44BC-...)
    final chunks = <String>[];
    for (int i = 0; i < rawString.length; i += 4) {
      final end = (i + 4 <= rawString.length) ? i + 4 : rawString.length;
      chunks.add(rawString.substring(i, end));
    }
    return chunks.join('-');
  }

  /// Parses and error-tolerantly normalizes a Crockford's Base32 Secret Key back to 16 bytes.
  /// Automatically fixes:
  /// - Lowercase -> Uppercase
  /// - 'O' -> '0'
  /// - 'I' and 'L' -> '1'
  /// - Removes hyphens and spaces
  Uint8List decodeFromCrockford(String input) {
    String cleaned = input
        .toUpperCase()
        .replaceAll(RegExp(r'[-\s]'), '')
        .replaceAll('O', '0')
        .replaceAll('I', '1')
        .replaceAll('L', '1');

    if (cleaned.length != 26) {
      throw const FormatException('Invalid Secret Key length.');
    }

    BigInt value = BigInt.zero;
    for (int i = 0; i < cleaned.length; i++) {
      final char = cleaned[i];
      final index = _crockfordAlphabet.indexOf(char);
      if (index == -1) {
        throw FormatException('Invalid character in Secret Key: $char');
      }
      value = (value << 5) | BigInt.from(index);
    }

    if ((value >> 128) > BigInt.zero) {
      throw const FormatException('Secret Key value exceeds 128-bit bounds.');
    }

    // Extract 16 bytes (128 bits)
    final bytes = Uint8List(16);
    for (int i = 15; i >= 0; i--) {
      bytes[i] = (value & BigInt.from(0xFF)).toInt();
      value = value >> 8;
    }
    return bytes;
  }

  /// Retrieves the Secret Key from local native secure storage (Keychain/Keystore).
  Future<String?> getSecretKey() async {
    return await _storage.read(key: _storageKey);
  }

  /// Saves the Secret Key into native secure storage with canonical Crockford Base32 normalization.
  Future<void> saveSecretKey(String secretKey) async {
    String normalized = secretKey.trim();
    try {
      normalized = encodeToCrockford(decodeFromCrockford(secretKey));
    } catch (_) {}
    await _storage.write(key: _storageKey, value: normalized);
  }

  /// Generates a new 128-bit Secret Key, saves it locally, and returns the Crockford Base32 representation.
  Future<String> generateAndSaveSecretKey() async {
    final bytes = generateRandomSecretKeyBytes();
    final crockfordKey = encodeToCrockford(bytes);
    await saveSecretKey(crockfordKey);
    return crockfordKey;
  }

  /// Clears the local Secret Key (used during Factory Reset).
  Future<void> clearSecretKey() async {
    await _storage.delete(key: _storageKey);
  }

  /// Creates a self-contained encrypted envelope for Google Drive appDataFolder:
  /// [12-byte Nonce] || [32-byte Salt] || [Ciphertext] || [16-byte MAC Tag]
  Future<Uint8List> encryptSecretKeyForCloud(
    String masterPassphrase,
    String secretKey,
  ) async {
    // Generate 32-byte salt
    final random = Random.secure();
    final salt = Uint8List(32);
    for (int i = 0; i < 32; i++) {
      salt[i] = random.nextInt(256);
    }

    // Derive encryption key via Argon2id in background isolate
    final keyBytes = await Isolate.run(() async {
      final argon2 = Argon2id(
        parallelism: 4,
        memory: 65536,
        iterations: 3,
        hashLength: 32,
      );
      final derived = await argon2.deriveKey(
        secretKey: SecretKey(utf8.encode(masterPassphrase)),
        nonce: salt,
      );
      return await derived.extractBytes();
    });

    final key = SecretKey(keyBytes);
    final secretBox = await _aesGcm.encrypt(
      utf8.encode(secretKey),
      secretKey: key,
    );

    // Combine: [12-byte nonce] + [32-byte salt] + [ciphertext] + [16-byte mac]
    final envelope = Uint8List.fromList([
      ...secretBox.nonce,
      ...salt,
      ...secretBox.cipherText,
      ...secretBox.mac.bytes,
    ]);

    return envelope;
  }

  /// Decrypts a self-contained envelope downloaded from Google Drive appDataFolder.
  /// Throws if Master Passphrase is incorrect or envelope is tampered.
  Future<String> decryptSecretKeyFromCloud(
    String masterPassphrase,
    Uint8List envelope,
  ) async {
    const nonceLength = 12;
    const saltLength = 32;
    const macLength = 16;
    const minLength = nonceLength + saltLength + macLength + 1;

    if (envelope.length < minLength) {
      throw const FormatException('Invalid cloud Secret Key envelope format.');
    }

    final nonce = envelope.sublist(0, nonceLength);
    final salt = envelope.sublist(nonceLength, nonceLength + saltLength);
    final cipherText = envelope.sublist(
      nonceLength + saltLength,
      envelope.length - macLength,
    );
    final macBytes = envelope.sublist(envelope.length - macLength);

    // Derive key via Argon2id
    final keyBytes = await Isolate.run(() async {
      final argon2 = Argon2id(
        parallelism: 4,
        memory: 65536,
        iterations: 3,
        hashLength: 32,
      );
      final derived = await argon2.deriveKey(
        secretKey: SecretKey(utf8.encode(masterPassphrase)),
        nonce: salt,
      );
      return await derived.extractBytes();
    });

    final key = SecretKey(keyBytes);
    final secretBox = SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes));

    final decryptedBytes = await _aesGcm.decrypt(secretBox, secretKey: key);
    return utf8.decode(decryptedBytes);
  }
}

