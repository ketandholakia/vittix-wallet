import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Thrown for a malformed, truncated, unsupported or unauthentic
/// [BackupContainerCodec] container.
class BackupContainerException implements Exception {
  const BackupContainerException(this.message);

  final String message;

  @override
  String toString() => message;
}

int _readUint32Le(List<int> bytes, int offset) =>
    bytes[offset] |
    (bytes[offset + 1] << 8) |
    (bytes[offset + 2] << 16) |
    (bytes[offset + 3] << 24);

void _writeUint32Le(Uint8List out, int offset, int value) {
  out[offset] = value & 0xFF;
  out[offset + 1] = (value >> 8) & 0xFF;
  out[offset + 2] = (value >> 16) & 0xFF;
  out[offset + 3] = (value >> 24) & 0xFF;
}

/// Key-derivation function identifier byte (M1.0 contract §5.1).
enum BackupKdfId {
  argon2id(0x01),
  pbkdf2HmacSha256(0x02);

  const BackupKdfId(this.byte);

  final int byte;

  static BackupKdfId fromByte(int byte) {
    for (final id in values) {
      if (id.byte == byte) return id;
    }
    throw BackupContainerException(
      'Backup uses an unsupported key derivation function ($byte).',
    );
  }

  String get manifestName => switch (this) {
    BackupKdfId.argon2id => 'argon2id',
    BackupKdfId.pbkdf2HmacSha256 => 'pbkdf2-hmac-sha256',
  };
}

/// KDF parameters exactly as encoded in the container header
/// (M1.0 contract §5.2).
class BackupKdfParameters {
  const BackupKdfParameters.argon2id({
    required this.parallelism,
    required this.memoryKib,
    required this.iterations,
    this.hashLength = 32,
  }) : id = BackupKdfId.argon2id;

  const BackupKdfParameters.pbkdf2({required this.iterations})
    : id = BackupKdfId.pbkdf2HmacSha256,
      parallelism = 0,
      memoryKib = 0,
      hashLength = 32;

  /// Provisional defaults from the M1.0 contract (§7.4). They stay provisional
  /// until the low-end Android benchmark gate passes (M1.2 report).
  static const BackupKdfParameters provisionalArgon2id =
      BackupKdfParameters.argon2id(
        parallelism: 2,
        memoryKib: 65536,
        iterations: 3,
      );

  static const BackupKdfParameters fallbackPbkdf2 = BackupKdfParameters.pbkdf2(
    iterations: 600000,
  );

  final BackupKdfId id;
  final int parallelism;
  final int memoryKib;
  final int iterations;
  final int hashLength;

  Uint8List encode() {
    switch (id) {
      case BackupKdfId.argon2id:
        final out = Uint8List(16);
        _writeUint32Le(out, 0, parallelism);
        _writeUint32Le(out, 4, memoryKib);
        _writeUint32Le(out, 8, iterations);
        _writeUint32Le(out, 12, hashLength);
        return out;
      case BackupKdfId.pbkdf2HmacSha256:
        final out = Uint8List(4);
        _writeUint32Le(out, 0, iterations);
        return out;
    }
  }

  /// Decodes and range-checks a header parameter block. The block length is
  /// exact per KDF (argon2id: 16, pbkdf2: 4) — see the M1.0 contract defect
  /// noted in the M1.2 report (the general §5.1 bound is 4..64 bytes).
  static BackupKdfParameters decode(BackupKdfId id, Uint8List block) {
    switch (id) {
      case BackupKdfId.argon2id:
        if (block.length != 16) {
          throw const BackupContainerException(
            'Malformed container: unexpected Argon2id parameter block length.',
          );
        }
        final parallelism = _readUint32Le(block, 0);
        final memoryKib = _readUint32Le(block, 4);
        final iterations = _readUint32Le(block, 8);
        final hashLength = _readUint32Le(block, 12);
        if (parallelism < 1 || parallelism > 16) {
          throw const BackupContainerException(
            'Malformed container: Argon2id parallelism out of range.',
          );
        }
        if (memoryKib < 8 * parallelism || memoryKib > 1048576) {
          throw const BackupContainerException(
            'Malformed container: Argon2id memory out of range.',
          );
        }
        if (iterations < 1 || iterations > 16) {
          throw const BackupContainerException(
            'Malformed container: Argon2id iterations out of range.',
          );
        }
        if (hashLength != 32) {
          throw const BackupContainerException(
            'Malformed container: unsupported Argon2id key length.',
          );
        }
        return BackupKdfParameters.argon2id(
          parallelism: parallelism,
          memoryKib: memoryKib,
          iterations: iterations,
          hashLength: hashLength,
        );
      case BackupKdfId.pbkdf2HmacSha256:
        if (block.length != 4) {
          throw const BackupContainerException(
            'Malformed container: unexpected PBKDF2 parameter block length.',
          );
        }
        final iterations = _readUint32Le(block, 0);
        if (iterations < 1) {
          throw const BackupContainerException(
            'Malformed container: PBKDF2 iteration count out of range.',
          );
        }
        return BackupKdfParameters.pbkdf2(iterations: iterations);
    }
  }

  Map<String, Object?> toJson() => switch (id) {
    BackupKdfId.argon2id => {
      'algorithm': id.manifestName,
      'parallelism': parallelism,
      'memory_kib': memoryKib,
      'iterations': iterations,
      'hash_len': hashLength,
    },
    BackupKdfId.pbkdf2HmacSha256 => {
      'algorithm': id.manifestName,
      'iterations': iterations,
      'hash_len': hashLength,
    },
  };

  bool matchesJson(Map<Object?, Object?> json) {
    if (json['algorithm'] != id.manifestName) return false;
    if (json['hash_len'] != hashLength) return false;
    if (json['iterations'] != iterations) return false;
    switch (id) {
      case BackupKdfId.argon2id:
        return json['parallelism'] == parallelism &&
            json['memory_kib'] == memoryKib;
      case BackupKdfId.pbkdf2HmacSha256:
        return true;
    }
  }
}

/// The authenticated manifest carried inside the encrypted plaintext
/// (M1.0 contract §6).
class BackupManifest {
  const BackupManifest({
    required this.createdAtUtc,
    required this.applicationVersion,
    required this.databaseSchemaVersion,
    required this.payloadType,
    required this.payloadSize,
    required this.payloadSha256,
    required this.kdfParameters,
  }) : manifestVersion = 1;

  static const int currentManifestVersion = 1;
  static const String payloadTypeSqlite = 'sqlite';
  static const String payloadTypeSqlcipher = 'sqlite_sqlcipher';
  static const Set<String> supportedPayloadTypes = {
    payloadTypeSqlite,
    payloadTypeSqlcipher,
  };

  final int manifestVersion;
  final String createdAtUtc;
  final String applicationVersion;
  final int databaseSchemaVersion;
  final String payloadType;
  final int payloadSize;
  final String payloadSha256;
  final BackupKdfParameters kdfParameters;

  Map<String, Object?> toJson() => {
    'format': 'vittix-backup',
    'manifest_version': manifestVersion,
    'created_at_utc': createdAtUtc,
    'application_version': applicationVersion,
    'database_schema_version': databaseSchemaVersion,
    'payload_type': payloadType,
    'payload_size': payloadSize,
    'payload_sha256': payloadSha256,
    'kdf': kdfParameters.id.manifestName,
    'kdf_parameters': kdfParameters.toJson(),
    'encryption_algorithm': 'aes-256-gcm',
    'encryption_parameters': {'nonce_len': 12, 'tag_len': 16},
  };

  /// Strict parse per the M1.0 contract: unknown fields are ignored, missing
  /// required fields, wrong types and header/manifest KDF mismatches are
  /// rejected.
  static BackupManifest parse(
    String jsonText, {
    required BackupKdfParameters headerKdfParameters,
  }) {
    final Object? decoded;
    try {
      decoded = json.decode(jsonText);
    } on FormatException {
      throw const BackupContainerException(
        'Malformed container: the backup manifest is not valid JSON.',
      );
    }
    if (decoded is! Map<String, Object?>) {
      throw const BackupContainerException(
        'Malformed container: the backup manifest is not an object.',
      );
    }

    void require(bool condition, String problem) {
      if (!condition) {
        throw BackupContainerException('Malformed container: $problem');
      }
    }

    require(decoded['format'] == 'vittix-backup', 'unknown backup format.');
    final manifestVersion = decoded['manifest_version'];
    require(
      manifestVersion is int && manifestVersion == currentManifestVersion,
      'the backup manifest version is not supported '
      '($manifestVersion). Update the application.',
    );

    final createdAt = decoded['created_at_utc'];
    if (createdAt is! String || DateTime.tryParse(createdAt) == null) {
      throw const BackupContainerException(
        'Malformed container: invalid creation timestamp.',
      );
    }
    final applicationVersion = decoded['application_version'];
    if (applicationVersion is! String ||
        applicationVersion.isEmpty ||
        applicationVersion.length > 32) {
      throw const BackupContainerException(
        'Malformed container: invalid application version.',
      );
    }
    final schemaVersion = decoded['database_schema_version'];
    if (schemaVersion is! int || schemaVersion < 1) {
      throw const BackupContainerException(
        'Malformed container: invalid database schema version.',
      );
    }

    final payloadType = decoded['payload_type'];
    if (payloadType is! String ||
        !BackupManifest.supportedPayloadTypes.contains(payloadType)) {
      throw const BackupContainerException(
        'Malformed container: unsupported payload type.',
      );
    }
    final payloadSize = decoded['payload_size'];
    if (payloadSize is! int || payloadSize < 32) {
      throw const BackupContainerException(
        'Malformed container: invalid payload size.',
      );
    }
    final payloadSha256 = decoded['payload_sha256'];
    if (payloadSha256 is! String ||
        payloadSha256.length != 64 ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(payloadSha256)) {
      throw const BackupContainerException(
        'Malformed container: invalid payload checksum.',
      );
    }

    final kdfName = decoded['kdf'];
    if (kdfName is! String || kdfName != headerKdfParameters.id.manifestName) {
      throw const BackupContainerException(
        'Malformed container: the manifest does not match the container '
        'header (KDF mismatch).',
      );
    }
    final kdfJson = decoded['kdf_parameters'];
    if (kdfJson is! Map || !headerKdfParameters.matchesJson(kdfJson)) {
      throw const BackupContainerException(
        'Malformed container: the manifest does not match the container '
        'header (KDF mismatch).',
      );
    }
    if (decoded['encryption_algorithm'] != 'aes-256-gcm') {
      throw const BackupContainerException(
        'Malformed container: unsupported encryption algorithm.',
      );
    }
    final encryptionParameters = decoded['encryption_parameters'];
    if (encryptionParameters is! Map ||
        encryptionParameters['nonce_len'] != 12 ||
        encryptionParameters['tag_len'] != 16) {
      throw const BackupContainerException(
        'Malformed container: unsupported encryption parameters.',
      );
    }

    return BackupManifest(
      createdAtUtc: createdAt,
      applicationVersion: applicationVersion,
      databaseSchemaVersion: schemaVersion,
      payloadType: payloadType,
      payloadSize: payloadSize,
      payloadSha256: payloadSha256,
      kdfParameters: headerKdfParameters,
    );
  }
}

/// One decoded VITTIXENC2 container.
class BackupContainerContent {
  const BackupContainerContent({required this.manifest, required this.payload});

  final BackupManifest manifest;
  final Uint8List payload;
}

/// Encoder/decoder for the VITTIXENC2 portable backup container, implementing
/// the M1.0 security contract byte-for-byte (§5).
class BackupContainerCodec {
  BackupContainerCodec._();

  static final List<int> _magic = utf8.encode('VITTIXENC2');
  static const int _containerVersion = 2;
  static const int _saltLength = 16;
  static const int _nonceLength = 12;
  static const int _tagLength = 16;
  static const int _maxManifestLength = 65536;

  static final Cipher _cipher = AesGcm.with256bits();

  /// Lowercase hex SHA-256 of [bytes], the manifest's checksum representation
  /// (M1.0 contract §6).
  static Future<String> sha256Hex(List<int> bytes) async {
    final digest = await Sha256().hash(bytes);
    return digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Password normalization — the ratified VITTIXENC2 policy (M1.0 contract
  /// §7.3, erratum ratified at M1.2 closure): the identity transform. Password
  /// bytes are used exactly as entered; the same transform MUST be applied on
  /// create and restore, which keeps round-trips and cross-device restores
  /// consistent for identical input. Visually equivalent but differently
  /// encoded passwords (e.g. precomposed vs decomposed accents) therefore
  /// derive different keys — a documented consequence. NFC normalization is a
  /// possible future VITTIXENC3 feature and MUST NOT be added to V2 without a
  /// new container version.
  static String normalizePassword(String password) => password;

  /// Encodes a VITTIXENC2 container (M1.0 contract §5.1).
  static Future<Uint8List> encode({
    required String password,
    required BackupKdfParameters kdfParameters,
    required BackupManifest manifest,
    required List<int> payload,
  }) async {
    final salt = _randomBytes(_saltLength);
    final nonce = _randomBytes(_nonceLength);
    final key = await _deriveKey(kdfParameters, password, salt);
    final manifestJson = utf8.encode(json.encode(manifest.toJson()));
    if (manifestJson.length > _maxManifestLength) {
      throw const BackupContainerException(
        'Malformed container: manifest exceeds the length limit.',
      );
    }

    // Authenticated plaintext: u32le(manifest_len) ∥ manifest ∥ payload.
    final clear = Uint8List(4 + manifestJson.length + payload.length);
    _writeUint32Le(clear, 0, manifestJson.length);
    clear.setAll(4, manifestJson);
    clear.setAll(4 + manifestJson.length, payload);

    final box = await _cipher.encrypt(clear, secretKey: key, nonce: nonce);
    final kdfBlock = kdfParameters.encode();

    final out = BytesBuilder();
    out.add(_magic);
    out.addByte(_containerVersion);
    out.addByte(kdfParameters.id.byte);
    out.add(_uint32Le(kdfBlock.length));
    out.add(kdfBlock);
    out.add(salt);
    out.add(nonce);
    out.add(_uint32Le(clear.length));
    out.add(box.cipherText);
    out.add(box.mac.bytes);
    return out.toBytes();
  }

  /// Decodes and fully authenticates a VITTIXENC2 container. Every length is
  /// validated against the actual file length before any allocation, GCM
  /// authentication happens before the manifest or payload are trusted, and
  /// the payload size and SHA-256 checksum are verified against the manifest.
  static Future<BackupContainerContent> decode(
    List<int> bytes, {
    required String password,
  }) async {
    final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    // magic(10) version(1) kdfId(1) paramsLen(4) minParams(4) salt(16)
    // nonce(12) cipherLen(4) tag(16)
    const minimumLength =
        10 + 1 + 1 + 4 + 4 + _saltLength + _nonceLength + 4 + _tagLength;
    if (data.length < minimumLength) {
      throw const BackupContainerException('Backup file is truncated.');
    }
    if (!startsWithMagic(data, _magic)) {
      throw const BackupContainerException('Not a Vittix portable backup.');
    }
    if (data[10] != _containerVersion) {
      throw BackupContainerException(
        'Backup uses an unsupported format version (${data[10]}). '
        'Update the application.',
      );
    }
    final kdfId = BackupKdfId.fromByte(data[11]);
    final paramsLength = _readUint32Le(data, 12);
    if (paramsLength < 4 || paramsLength > 64) {
      throw const BackupContainerException(
        'Malformed container: invalid KDF parameter block length.',
      );
    }
    if (data.length < minimumLength - 4 + paramsLength) {
      throw const BackupContainerException('Backup file is truncated.');
    }
    final kdfParameters = BackupKdfParameters.decode(
      kdfId,
      Uint8List.sublistView(data, 16, 16 + paramsLength),
    );

    final saltStart = 16 + paramsLength;
    final nonceStart = saltStart + _saltLength;
    final cipherLengthStart = nonceStart + _nonceLength;
    final salt = Uint8List.sublistView(
      data,
      saltStart,
      saltStart + _saltLength,
    );
    final nonce = Uint8List.sublistView(
      data,
      nonceStart,
      nonceStart + _nonceLength,
    );
    final cipherLength = _readUint32Le(data, cipherLengthStart);
    final expectedLength = cipherLengthStart + 4 + cipherLength + _tagLength;
    // The plaintext is at least manifest_len(4) + minimal manifest(2) +
    // minimal payload(32) bytes.
    if (cipherLength < 38 || data.length != expectedLength) {
      throw const BackupContainerException(
        'Malformed container: length fields are inconsistent '
        '(the file is truncated or has trailing data).',
      );
    }

    final key = await _deriveKey(kdfParameters, password, salt);
    final cipherText = Uint8List.sublistView(
      data,
      cipherLengthStart + 4,
      cipherLengthStart + 4 + cipherLength,
    );
    final mac = Mac(
      Uint8List.sublistView(data, expectedLength - _tagLength, expectedLength),
    );
    final Uint8List clear;
    try {
      final box = SecretBox(cipherText, nonce: nonce, mac: mac);
      clear = Uint8List.fromList(await _cipher.decrypt(box, secretKey: key));
    } on SecretBoxAuthenticationError {
      throw const BackupContainerException(
        'Wrong password or corrupted backup.',
      );
    }

    if (clear.length < 4) {
      throw const BackupContainerException('Backup file is truncated.');
    }
    final manifestLength = _readUint32Le(clear, 0);
    if (manifestLength < 2 || manifestLength > _maxManifestLength) {
      throw const BackupContainerException(
        'Malformed container: manifest length out of range.',
      );
    }
    if (clear.length < 4 + manifestLength + 32) {
      throw const BackupContainerException('Backup file is truncated.');
    }
    final manifestJson = utf8.decode(
      Uint8List.sublistView(clear, 4, 4 + manifestLength),
    );
    final payload = Uint8List.sublistView(clear, 4 + manifestLength);

    final manifest = BackupManifest.parse(
      manifestJson,
      headerKdfParameters: kdfParameters,
    );
    if (manifest.payloadSize != payload.length) {
      throw const BackupContainerException(
        'Malformed container: payload size does not match the manifest.',
      );
    }
    final payloadHash = (await Sha256().hash(payload)).bytes;
    final expectedHash = _unhex(manifest.payloadSha256);
    for (var i = 0; i < expectedHash.length; i++) {
      if (payloadHash[i] != expectedHash[i]) {
        throw const BackupContainerException(
          'Malformed container: payload checksum does not match the manifest.',
        );
      }
    }

    return BackupContainerContent(manifest: manifest, payload: payload);
  }

  static Future<SecretKey> _deriveKey(
    BackupKdfParameters parameters,
    String password,
    List<int> salt,
  ) async {
    final secret = SecretKey(utf8.encode(normalizePassword(password)));
    switch (parameters.id) {
      case BackupKdfId.argon2id:
        return Argon2id(
          parallelism: parameters.parallelism,
          memory: parameters.memoryKib,
          iterations: parameters.iterations,
          hashLength: parameters.hashLength,
        ).deriveKey(secretKey: secret, nonce: salt);
      case BackupKdfId.pbkdf2HmacSha256:
        return Pbkdf2(
          macAlgorithm: Hmac.sha256(),
          iterations: parameters.iterations,
          bits: parameters.hashLength * 8,
        ).deriveKey(secretKey: secret, nonce: salt);
    }
  }

  static Uint8List _randomBytes(int count) {
    final random = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(count, (_) => random.nextInt(256)),
    );
  }

  static Uint8List _uint32Le(int value) {
    final out = Uint8List(4);
    _writeUint32Le(out, 0, value);
    return out;
  }

  /// Returns true when [bytes] begins with the given ASCII magic prefix.
  static bool startsWithMagic(List<int> bytes, List<int> prefix) {
    if (bytes.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (bytes[i] != prefix[i]) return false;
    }
    return true;
  }

  static Uint8List _unhex(String hex) {
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }
}
