import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:pointycastle/export.dart' as pc;

/// Holds an ephemeral TLS [SecurityContext] and its SHA-256 certificate
/// fingerprint for in-app verification.
class TlsCertificateBundle {
  final SecurityContext securityContext;
  final String sha256Fingerprint;

  const TlsCertificateBundle({
    required this.securityContext,
    required this.sha256Fingerprint,
  });
}

/// Generates ephemeral self-signed X.509 v3 TLS certificates in pure Dart
/// using ECDSA P-256 so local Wi-Fi transfer sessions can run over HTTPS
/// without external CA or native OpenSSL dependencies.
class TlsCertificateHelper {
  /// Creates a [TlsCertificateBundle] whose certificate includes SAN entries for
  /// all provided IPv4 [ipAddresses], `127.0.0.1`, and `localhost`.
  static Future<TlsCertificateBundle> createSelfSignedContext({
    required List<String> ipAddresses,
  }) async {
    final secureRandom = pc.FortunaRandom()
      ..seed(pc.KeyParameter(_randomBytes(32)));

    final domainParams = pc.ECDomainParameters('prime256v1');
    final keyGen = pc.ECKeyGenerator()
      ..init(
        pc.ParametersWithRandom(
          pc.ECKeyGeneratorParameters(domainParams),
          secureRandom,
        ),
      );
    final pair = keyGen.generateKeyPair();
    final privKey = pair.privateKey as pc.ECPrivateKey;
    final pubKey = pair.publicKey as pc.ECPublicKey;

    final dBytes = _bigIntToFixedBytes(privKey.d!, 32);
    final xBytes = _bigIntToFixedBytes(pubKey.Q!.x!.toBigInteger()!, 32);
    final yBytes = _bigIntToFixedBytes(pubKey.Q!.y!.toBigInteger()!, 32);
    final uncompressedPublicKey = Uint8List.fromList([0x04, ...xBytes, ...yBytes]);

    final pkcs8Der = _buildPkcs8EcPrivateKey(dBytes, uncompressedPublicKey);
    final tbsCert = _buildTbsCertificate(
      publicKeyBytes: uncompressedPublicKey,
      ipAddresses: ipAddresses,
    );

    final signer = pc.ECDSASigner(pc.SHA256Digest(), pc.HMac(pc.SHA256Digest(), 64))
      ..init(true, pc.PrivateKeyParameter<pc.ECPrivateKey>(privKey));
    final sig = signer.generateSignature(tbsCert) as pc.ECSignature;
    final ecdsaSigDer = _derSequence([
      _derPositiveInteger(_bigIntToBytes(sig.r)),
      _derPositiveInteger(_bigIntToBytes(sig.s)),
    ]);

    final certDer = _derSequence([
      tbsCert,
      _ecdsaSha256AlgId(),
      _derBitString(ecdsaSigDer),
    ]);

    final keyPem = _toPem('PRIVATE KEY', pkcs8Der);
    final certPem = _toPem('CERTIFICATE', certDer);

    final context = SecurityContext()
      ..useCertificateChainBytes(utf8.encode(certPem))
      ..usePrivateKeyBytes(utf8.encode(keyPem));

    final digest = crypto.sha256.convert(certDer);
    final fingerprint = digest.bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(':');

    return TlsCertificateBundle(
      securityContext: context,
      sha256Fingerprint: fingerprint,
    );
  }

  static Uint8List _randomBytes(int length) {
    final rng = Random.secure();
    return Uint8List.fromList(List<int>.generate(length, (_) => rng.nextInt(256)));
  }

  static Uint8List _bigIntToBytes(BigInt number) {
    if (number == BigInt.zero) return Uint8List.fromList([0]);
    var n = number;
    final bytes = <int>[];
    while (n > BigInt.zero) {
      bytes.insert(0, (n & BigInt.from(0xFF)).toInt());
      n >>= 8;
    }
    return Uint8List.fromList(bytes);
  }

  static Uint8List _bigIntToFixedBytes(BigInt number, int length) {
    final raw = _bigIntToBytes(number);
    return _padOrTrim32(raw);
  }

  static Uint8List _buildPkcs8EcPrivateKey(
    Uint8List dBytes,
    Uint8List uncompressedPublicKey,
  ) {
    // ECPrivateKey ::= SEQUENCE {
    //   version INTEGER { ecPrivkeyVer1(1) },
    //   privateKey OCTET STRING,
    //   publicKey [1] EXPLICIT BIT STRING
    // }
    final ecPrivateKey = _derSequence([
      _derInteger(Uint8List.fromList([1])),
      _derOctetString(dBytes),
      _derExplicitTag(0xA1, _derBitString(uncompressedPublicKey)),
    ]);

    // PrivateKeyInfo ::= SEQUENCE {
    //   version INTEGER (0),
    //   privateKeyAlgorithm AlgorithmIdentifier { ecPublicKey, prime256v1 },
    //   privateKey OCTET STRING (ecPrivateKey)
    // }
    return _derSequence([
      _derInteger(Uint8List.fromList([0])),
      _ecPublicKeyP256AlgId(),
      _derOctetString(ecPrivateKey),
    ]);
  }

  static Uint8List _buildTbsCertificate({
    required Uint8List publicKeyBytes,
    required List<String> ipAddresses,
  }) {
    final rng = Random.secure();
    final serial = Uint8List(16);
    for (var i = 0; i < serial.length; i++) {
      serial[i] = rng.nextInt(256);
    }
    serial[0] &= 0x7F; // Ensure positive INTEGER
    if (serial[0] == 0) serial[0] = 0x01;

    final now = DateTime.now().toUtc();
    final notBefore = now.subtract(const Duration(hours: 1));
    final notAfter = now.add(const Duration(days: 7));

    final commonName = _derSequence([
      _derSet([
        _derSequence([
          _derOid([2, 5, 4, 3]), // commonName
          _derUtf8String('One WiFi Transfer'),
        ]),
      ]),
    ]);

    final subjectPublicKeyInfo = _derSequence([
      _ecPublicKeyP256AlgId(),
      _derBitString(publicKeyBytes),
    ]);

    final sanEntries = <Uint8List>[];
    final seenIps = <String>{};
    for (final ip in [...ipAddresses, '127.0.0.1']) {
      if (!seenIps.add(ip)) continue;
      final parsed = InternetAddress.tryParse(ip);
      if (parsed != null && parsed.type == InternetAddressType.IPv4) {
        // GeneralName iPAddress [7] IMPLICIT OCTET STRING
        sanEntries.add(_derPrimitiveTag(0x87, parsed.rawAddress));
      }
    }
    // GeneralName dNSName [2] IMPLICIT IA5String
    sanEntries.add(
      _derPrimitiveTag(0x82, Uint8List.fromList(utf8.encode('localhost'))),
    );

    final extensions = _derSequence([
      // BasicConstraints: CA=FALSE (critical)
      _derSequence([
        _derOid([2, 5, 29, 19]),
        _derBoolean(true),
        _derOctetString(_derSequence([])),
      ]),
      // KeyUsage: digitalSignature (bit 0) | keyEncipherment (bit 2)
      _derSequence([
        _derOid([2, 5, 29, 15]),
        _derBoolean(true),
        _derOctetString(_derBitString(Uint8List.fromList([0xA0]), unusedBits: 5)),
      ]),
      // ExtKeyUsage: id-kp-serverAuth
      _derSequence([
        _derOid([2, 5, 29, 37]),
        _derOctetString(_derSequence([_derOid([1, 3, 6, 1, 5, 5, 7, 3, 1])])),
      ]),
      // SubjectAltName
      _derSequence([
        _derOid([2, 5, 29, 17]),
        _derOctetString(_derSequence(sanEntries)),
      ]),
    ]);

    return _derSequence([
      _derExplicitTag(0xA0, _derInteger(Uint8List.fromList([2]))), // v3
      _derInteger(serial),
      _ecdsaSha256AlgId(),
      commonName, // issuer
      _derSequence([
        _derUtcTime(notBefore),
        _derUtcTime(notAfter),
      ]),
      commonName, // subject
      subjectPublicKeyInfo,
      _derExplicitTag(0xA3, extensions),
    ]);
  }

  static Uint8List _ecPublicKeyP256AlgId() => _derSequence([
        _derOid([1, 2, 840, 10045, 2, 1]), // id-ecPublicKey
        _derOid([1, 2, 840, 10045, 3, 1, 7]), // prime256v1 (secp256r1)
      ]);

  static Uint8List _ecdsaSha256AlgId() => _derSequence([
        _derOid([1, 2, 840, 10045, 4, 3, 2]), // ecdsa-with-SHA256
      ]);

  static Uint8List _padOrTrim32(List<int> bytes) {
    if (bytes.length == 32) return Uint8List.fromList(bytes);
    if (bytes.length > 32) {
      return Uint8List.fromList(bytes.sublist(bytes.length - 32));
    }
    final out = Uint8List(32);
    out.setRange(32 - bytes.length, 32, bytes);
    return out;
  }

  static String _toPem(String label, Uint8List der) {
    final b64 = base64.encode(der);
    final buf = StringBuffer('-----BEGIN $label-----\n');
    for (var i = 0; i < b64.length; i += 64) {
      final end = (i + 64 < b64.length) ? i + 64 : b64.length;
      buf.writeln(b64.substring(i, end));
    }
    buf.write('-----END $label-----\n');
    return buf.toString();
  }

  // --- Minimal ASN.1 DER primitives ---

  static Uint8List _derWrap(int tag, Uint8List content) {
    final len = content.length;
    final header = <int>[tag];
    if (len < 0x80) {
      header.add(len);
    } else {
      final lenBytes = <int>[];
      var n = len;
      while (n > 0) {
        lenBytes.insert(0, n & 0xFF);
        n >>= 8;
      }
      header.add(0x80 | lenBytes.length);
      header.addAll(lenBytes);
    }
    return Uint8List.fromList([...header, ...content]);
  }

  static Uint8List _derSequence(List<Uint8List> items) {
    final total = items.fold<int>(0, (sum, item) => sum + item.length);
    final content = Uint8List(total);
    var offset = 0;
    for (final item in items) {
      content.setRange(offset, offset + item.length, item);
      offset += item.length;
    }
    return _derWrap(0x30, content);
  }

  static Uint8List _derSet(List<Uint8List> items) {
    final total = items.fold<int>(0, (sum, item) => sum + item.length);
    final content = Uint8List(total);
    var offset = 0;
    for (final item in items) {
      content.setRange(offset, offset + item.length, item);
      offset += item.length;
    }
    return _derWrap(0x31, content);
  }

  static Uint8List _derExplicitTag(int tag, Uint8List inner) =>
      _derWrap(tag, inner);

  static Uint8List _derPrimitiveTag(int tag, Uint8List bytes) =>
      _derWrap(tag, bytes);

  static Uint8List _derInteger(Uint8List bytes) => _derWrap(0x02, bytes);

  static Uint8List _derPositiveInteger(List<int> bytes) {
    var start = 0;
    while (start < bytes.length - 1 && bytes[start] == 0) {
      start++;
    }
    final trimmed = bytes.sublist(start);
    if (trimmed[0] >= 0x80) {
      return _derWrap(0x02, Uint8List.fromList([0x00, ...trimmed]));
    }
    return _derWrap(0x02, Uint8List.fromList(trimmed));
  }

  static Uint8List _derBitString(Uint8List bytes, {int unusedBits = 0}) =>
      _derWrap(0x03, Uint8List.fromList([unusedBits, ...bytes]));

  static Uint8List _derOctetString(Uint8List bytes) => _derWrap(0x04, bytes);

  static Uint8List _derBoolean(bool value) =>
      _derWrap(0x01, Uint8List.fromList([value ? 0xFF : 0x00]));

  static Uint8List _derUtf8String(String value) =>
      _derWrap(0x0C, Uint8List.fromList(utf8.encode(value)));

  static Uint8List _derUtcTime(DateTime utc) {
    String two(int v) => v.toString().padLeft(2, '0');
    final yy = two(utc.year % 100);
    final formatted =
        '$yy${two(utc.month)}${two(utc.day)}${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
    return _derWrap(0x17, Uint8List.fromList(utf8.encode(formatted)));
  }

  static Uint8List _derOid(List<int> arcs) {
    final out = <int>[arcs[0] * 40 + arcs[1]];
    for (var i = 2; i < arcs.length; i++) {
      var v = arcs[i];
      if (v < 128) {
        out.add(v);
      } else {
        final stack = <int>[];
        stack.add(v & 0x7F);
        v >>= 7;
        while (v > 0) {
          stack.add((v & 0x7F) | 0x80);
          v >>= 7;
        }
        out.addAll(stack.reversed);
      }
    }
    return _derWrap(0x06, Uint8List.fromList(out));
  }
}
