import 'dart:convert';
import 'dart:isolate';
import '../io_compat.dart' as io;
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

class CryptoService {
  final _aesGcm = AesGcm.with256bits();

  /// Generates a cryptographically secure random salt (32 bytes default)
  Future<List<int>> generateSalt({int length = 32}) async {
    final random = SecretKeyData.random(length: length);
    return random.extractBytes();
  }

  /// Derives a 256-bit SecretKey from password and salt using Argon2id
  /// (m=64MB, t=3, p=4) running in a background worker isolate.
  Future<SecretKey> deriveKey(String password, List<int> salt) async {
    final rawBytes = await Isolate.run(() async {
      final argon2 = Argon2id(
        parallelism: 4,
        memory: 65536, // 64 MB in 1kB blocks
        iterations: 3,
        hashLength: 32,
      );
      final secretKey = SecretKey(utf8.encode(password));
      final derived = await argon2.deriveKey(secretKey: secretKey, nonce: salt);
      return await derived.extractBytes();
    });
    return SecretKey(rawBytes);
  }

  /// Derives the raw 64-character hexadecimal key for SQLCipher
  Future<String> deriveHexKey(String password, List<int> salt) async {
    final key = await deriveKey(password, salt);
    final bytes = await key.extractBytes();
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Encrypts plaintext using AES-GCM with the derived key.
  /// Returns a Base64 string containing [nonce, ciphertext, mac]
  Future<String> encryptData(String plaintext, SecretKey key) async {
    final clearTextBytes = utf8.encode(plaintext);
    final secretBox = await _aesGcm.encrypt(clearTextBytes, secretKey: key);

    // Combine nonce, ciphertext, and mac into a single byte array
    final combinedBytes = [
      ...secretBox.nonce,
      ...secretBox.cipherText,
      ...secretBox.mac.bytes,
    ];

    return base64Encode(combinedBytes);
  }

  /// Decrypts a Base64 string back to plaintext using the derived key.
  Future<String> decryptData(String encryptedBase64, SecretKey key) async {
    final combinedBytes = base64Decode(encryptedBase64);

    // AES-GCM nonce is 12 bytes
    final nonceLength = 12;
    // MAC is 16 bytes for AesGcm.with256bits()
    final macLength = 16;

    if (combinedBytes.length < nonceLength + macLength) {
      throw const FormatException(
        "Invalid ciphertext length: minimum 28 bytes required.",
      );
    }

    final nonce = combinedBytes.sublist(0, nonceLength);
    final cipherText = combinedBytes.sublist(
      nonceLength,
      combinedBytes.length - macLength,
    );
    final macBytes = combinedBytes.sublist(combinedBytes.length - macLength);

    final secretBox = SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes));

    final clearTextBytes = await _aesGcm.decrypt(secretBox, secretKey: key);

    return utf8.decode(clearTextBytes);
  }

  /// Encrypts binary data using AES-GCM with the derived key.
  Future<List<int>> encryptBytes(
    List<int> clearTextBytes,
    SecretKey key,
  ) async {
    final secretBox = await _aesGcm.encrypt(clearTextBytes, secretKey: key);

    return [
      ...secretBox.nonce,
      ...secretBox.cipherText,
      ...secretBox.mac.bytes,
    ];
  }

  /// Decrypts binary data using AES-GCM with the derived key.
  Future<List<int>> decryptBytes(List<int> combinedBytes, SecretKey key) async {
    final nonceLength = 12;
    final macLength = 16;

    if (combinedBytes.length < nonceLength + macLength) {
      throw const FormatException(
        "Invalid ciphertext length: minimum 28 bytes required.",
      );
    }

    final nonce = combinedBytes.sublist(0, nonceLength);
    final cipherText = combinedBytes.sublist(
      nonceLength,
      combinedBytes.length - macLength,
    );
    final macBytes = combinedBytes.sublist(combinedBytes.length - macLength);

    final secretBox = SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes));

    return await _aesGcm.decrypt(secretBox, secretKey: key);
  }

  /// Encrypts a file using chunked streaming (1MB chunks) to avoid RAM limits.
  Future<void> encryptFileStream(
    io.File inputFile,
    io.File outputFile,
    SecretKey key, {
    void Function(int bytesProcessed, int totalBytes)? onProgress,
  }) async {
    final totalBytes = await inputFile.length();
    int bytesProcessed = 0;
    final inputStream = inputFile.openRead();
    final outputSink = outputFile.openWrite();

    try {
      await for (final chunk in inputStream) {
        final secretBox = await _aesGcm.encrypt(chunk, secretKey: key);

        final encryptedLength = secretBox.cipherText.length;
        final lengthBytes = ByteData(4);
        lengthBytes.setUint32(0, encryptedLength, Endian.big);

        outputSink.add(lengthBytes.buffer.asUint8List());
        outputSink.add(secretBox.nonce);
        outputSink.add(secretBox.cipherText);
        outputSink.add(secretBox.mac.bytes);

        bytesProcessed += chunk.length;
        onProgress?.call(bytesProcessed, totalBytes);
      }

      await outputSink.flush();
    } finally {
      await outputSink.close();
    }
  }

  /// Decrypts a file using chunked streaming.
  Future<void> decryptFileStream(
    io.File inputFile,
    io.File outputFile,
    SecretKey key,
  ) async {
    final inputStream = inputFile.openRead();
    final outputSink = outputFile.openWrite();

    final nonceLength = 12;
    final macLength = 16;

    final List<int> buffer = [];

    try {
      await for (final data in inputStream) {
        buffer.addAll(data);

        while (buffer.length >= 4) {
          final byteData = ByteData.sublistView(
            Uint8List.fromList(buffer.sublist(0, 4)),
          );
          final encryptedLength = byteData.getUint32(0, Endian.big);
          if (encryptedLength > 32 * 1024 * 1024) {
            throw const FormatException(
              "Encrypted chunk size exceeds maximum permitted 32MB limit.",
            );
          }
          final totalBlockSize = 4 + nonceLength + encryptedLength + macLength;

          if (buffer.length >= totalBlockSize) {
            final nonce = buffer.sublist(4, 4 + nonceLength);
            final cipherText = buffer.sublist(
              4 + nonceLength,
              4 + nonceLength + encryptedLength,
            );
            final macBytes = buffer.sublist(
              4 + nonceLength + encryptedLength,
              totalBlockSize,
            );

            final secretBox = SecretBox(
              cipherText,
              nonce: nonce,
              mac: Mac(macBytes),
            );
            final clearText = await _aesGcm.decrypt(secretBox, secretKey: key);

            outputSink.add(clearText);

            buffer.removeRange(0, totalBlockSize);
          } else {
            break; // Need more bytes to complete this block
          }
        }
      }

      if (buffer.isNotEmpty) {
        throw const FormatException(
          "Unexpected EOF: file contains incomplete or truncated encrypted block.",
        );
      }

      await outputSink.flush();
    } finally {
      await outputSink.close();
    }
  }
}
