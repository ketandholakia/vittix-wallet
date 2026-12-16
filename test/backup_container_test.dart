import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    show kCurrentSchemaVersion;
import 'package:vittix_wallet/core/services/backup_container.dart';
import 'package:vittix_wallet/core/services/backup_service.dart';

/// Tests for the VITTIXENC2 container codec (M1.0 contract §5–§7).
void main() {
  const password = 'correct horse battery staple';
  final payload = Uint8List.fromList(List.generate(2048, (i) => i % 256));

  /// Lightweight KDF for codec tests: the container parameters are inputs, so
  /// round-trip tests do not need the provisional 64 MiB production defaults.
  /// Keeping test derivations small avoids cross-isolate memory contention
  /// when the whole suite runs in parallel. The provisional production
  /// parameters are exercised by the dedicated benchmark test below.
  const kdfLight = BackupKdfParameters.argon2id(
    parallelism: 1,
    memoryKib: 8192,
    iterations: 1,
  );

  BackupManifest manifest({
    String payloadType = BackupManifest.payloadTypeSqlite,
    int payloadSize = 2048,
    String? payloadSha256,
    int schemaVersion = kCurrentSchemaVersion,
    BackupKdfParameters kdfParameters = kdfLight,
  }) {
    return BackupManifest(
      createdAtUtc: '2026-11-11T09:41:00.000Z',
      applicationVersion: '1.0.0+1',
      databaseSchemaVersion: schemaVersion,
      payloadType: payloadType,
      payloadSize: payloadSize,
      payloadSha256: payloadSha256 ?? '',
      kdfParameters: kdfParameters,
    );
  }

  Future<String> sha256Hex(List<int> bytes) =>
      BackupContainerCodec.sha256Hex(bytes);

  Uint8List u32Le(int value) {
    final out = Uint8List(4);
    out[0] = value & 0xFF;
    out[1] = (value >> 8) & 0xFF;
    out[2] = (value >> 16) & 0xFF;
    out[3] = (value >> 24) & 0xFF;
    return out;
  }

  Future<SecretKey> deriveFor(
    BackupKdfParameters parameters,
    String password,
    List<int> salt,
  ) {
    final secret = SecretKey(utf8.encode(password));
    return switch (parameters.id) {
      BackupKdfId.argon2id => Argon2id(
        parallelism: parameters.parallelism,
        memory: parameters.memoryKib,
        iterations: parameters.iterations,
        hashLength: parameters.hashLength,
      ).deriveKey(secretKey: secret, nonce: salt),
      BackupKdfId.pbkdf2HmacSha256 => Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: parameters.iterations,
        bits: 256,
      ).deriveKey(secretKey: secret, nonce: salt),
    };
  }

  /// Builds a container from raw parts so tests can tamper with every layer.
  Future<Uint8List> buildContainer({
    required String password,
    required BackupKdfParameters kdfParameters,
    required Map<String, Object?> manifestJson,
    required List<int> payload,
  }) async {
    final salt = Uint8List.fromList(List.filled(16, 7));
    final nonce = Uint8List.fromList(List.filled(12, 9));
    final manifestJsonBytes = utf8.encode(json.encode(manifestJson));
    final plain = BytesBuilder()
      ..add(u32Le(manifestJsonBytes.length))
      ..add(manifestJsonBytes)
      ..add(payload);
    final key = await deriveFor(kdfParameters, password, salt);
    final box = await AesGcm.with256bits().encrypt(
      plain.toBytes(),
      secretKey: key,
      nonce: nonce,
    );
    final out = BytesBuilder()
      ..add(utf8.encode('VITTIXENC2'))
      ..addByte(2)
      ..addByte(kdfParameters.id.byte)
      ..add(u32Le(kdfParameters.encode().length))
      ..add(kdfParameters.encode())
      ..add(salt)
      ..add(nonce)
      ..add(u32Le(plain.length))
      ..add(box.cipherText)
      ..add(box.mac.bytes);
    return out.toBytes();
  }

  group('VITTIXENC2 codec', () {
    test('round-trips a portable payload with a correct manifest', () async {
      final sha = await sha256Hex(payload);
      final container = await BackupContainerCodec.encode(
        password: password,
        manifest: manifest(payloadSha256: sha),
        kdfParameters: kdfLight,
        payload: payload,
      );

      final decoded = await BackupContainerCodec.decode(
        container,
        password: password,
      );
      expect(decoded.payload, equals(payload));
      expect(decoded.manifest.payloadType, BackupManifest.payloadTypeSqlite);
      expect(decoded.manifest.databaseSchemaVersion, kCurrentSchemaVersion);
      expect(decoded.manifest.applicationVersion, '1.0.0+1');
      expect(decoded.manifest.payloadSize, payload.length);
      expect(decoded.manifest.payloadSha256, sha);
      expect(decoded.manifest.manifestVersion, 1);
    });

    test('round-trips a device-bound payload', () async {
      final sha = await sha256Hex(payload);
      final container = await BackupContainerCodec.encode(
        password: password,
        kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        manifest: manifest(
          payloadType: BackupManifest.payloadTypeSqlcipher,
          payloadSha256: sha,
          kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        ),
        payload: payload,
      );

      final decoded = await BackupContainerCodec.decode(
        container,
        password: password,
      );
      expect(decoded.payload, equals(payload));
      expect(decoded.manifest.payloadType, BackupManifest.payloadTypeSqlcipher);
    });

    test('round-trips with the PBKDF2 fallback KDF', () async {
      final sha = await sha256Hex(payload);
      final container = await BackupContainerCodec.encode(
        password: password,
        kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        manifest: manifest(
          payloadSha256: sha,
          kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        ),
        payload: payload,
      );
      final decoded = await BackupContainerCodec.decode(
        container,
        password: password,
      );
      expect(decoded.payload, equals(payload));
    });

    test('tolerates unknown manifest fields', () async {
      final sha = await sha256Hex(payload);
      final json = manifest(payloadSha256: sha).toJson()
        ..['some_future_field'] = 'ignored'
        ..['another_one'] = 42;
      final container = await buildContainer(
        password: password,
        kdfParameters: kdfLight,
        manifestJson: json,
        payload: payload,
      );
      final decoded = await BackupContainerCodec.decode(
        container,
        password: password,
      );
      expect(decoded.payload, equals(payload));
    });

    test('rejects a wrong password', () async {
      final sha = await sha256Hex(payload);
      final container = await BackupContainerCodec.encode(
        password: password,
        manifest: manifest(payloadSha256: sha),
        kdfParameters: kdfLight,
        payload: payload,
      );
      expect(
        () => BackupContainerCodec.decode(container, password: 'wrong'),
        throwsA(
          isA<BackupContainerException>().having(
            (e) => e.message,
            'message',
            'Wrong password or corrupted backup.',
          ),
        ),
      );
    });

    test('rejects every tampered byte region', () async {
      final sha = await sha256Hex(payload);
      final container = await BackupContainerCodec.encode(
        password: password,
        kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        manifest: manifest(
          payloadSha256: sha,
          kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        ),
        payload: payload,
      );

      // The container is fully self-authenticating: flipping any byte in the
      // KDF parameters, salt, nonce, ciphertext or tag must fail
      // authentication (the plaintext layout has no unauthenticated region).
      final targets = <String, int>{
        'kdf parameter block': 16,
        'salt': 32,
        'nonce': 48,
        'ciphertext': 68,
        'tag': container.length - 1,
      };
      for (final entry in targets.entries) {
        final tampered = Uint8List.fromList(container);
        tampered[entry.value] ^= 0xFF;
        await expectLater(
          BackupContainerCodec.decode(tampered, password: password),
          throwsA(isA<BackupContainerException>()),
          reason: 'tampering with the ${entry.key} must be detected',
        );
      }
    });

    test('rejects truncated containers', () async {
      final sha = await sha256Hex(payload);
      final container = await BackupContainerCodec.encode(
        password: password,
        manifest: manifest(payloadSha256: sha),
        kdfParameters: kdfLight,
        payload: payload,
      );
      for (final length in [0, 5, 20, container.length - 1]) {
        await expectLater(
          BackupContainerCodec.decode(
            Uint8List.sublistView(container, 0, length),
            password: password,
          ),
          throwsA(isA<BackupContainerException>()),
          reason: 'truncation to $length bytes must be rejected',
        );
      }
    });

    test('rejects trailing bytes', () async {
      final sha = await sha256Hex(payload);
      final container = await BackupContainerCodec.encode(
        password: password,
        manifest: manifest(payloadSha256: sha),
        kdfParameters: kdfLight,
        payload: payload,
      );
      final withTrailing = Uint8List(container.length + 1)
        ..setRange(0, container.length, container)
        ..[container.length] = 0;
      await expectLater(
        BackupContainerCodec.decode(withTrailing, password: password),
        throwsA(
          isA<BackupContainerException>().having(
            (e) => e.message,
            'message',
            contains('trailing'),
          ),
        ),
      );
    });

    test('rejects an unsupported container version', () async {
      final sha = await sha256Hex(payload);
      final container = await BackupContainerCodec.encode(
        password: password,
        manifest: manifest(payloadSha256: sha),
        kdfParameters: kdfLight,
        payload: payload,
      );
      final tampered = Uint8List.fromList(container)..[10] = 3;
      await expectLater(
        BackupContainerCodec.decode(tampered, password: password),
        throwsA(
          isA<BackupContainerException>().having(
            (e) => e.message,
            'message',
            contains('unsupported format version'),
          ),
        ),
      );
    });

    test('rejects an unsupported KDF identifier', () async {
      final sha = await sha256Hex(payload);
      final container = await BackupContainerCodec.encode(
        password: password,
        manifest: manifest(payloadSha256: sha),
        kdfParameters: kdfLight,
        payload: payload,
      );
      final tampered = Uint8List.fromList(container)..[11] = 0x09;
      await expectLater(
        BackupContainerCodec.decode(tampered, password: password),
        throwsA(
          isA<BackupContainerException>().having(
            (e) => e.message,
            'message',
            contains('unsupported key derivation'),
          ),
        ),
      );
    });

    test('rejects out-of-range KDF parameters before allocating', () async {
      // memory below 8 * parallelism.
      const bad = BackupKdfParameters.argon2id(
        parallelism: 4,
        memoryKib: 16,
        iterations: 3,
      );
      expect(
        () => BackupKdfParameters.decode(BackupKdfId.argon2id, bad.encode()),
        throwsA(isA<BackupContainerException>()),
      );
      // Argon2id parameter block with the wrong length.
      expect(
        () => BackupKdfParameters.decode(BackupKdfId.argon2id, Uint8List(15)),
        throwsA(isA<BackupContainerException>()),
      );
    });

    test('does not leak the password in error messages', () async {
      final sha = await sha256Hex(payload);
      final container = await BackupContainerCodec.encode(
        password: password,
        kdfParameters: kdfLight,
        manifest: manifest(payloadSha256: sha),
        payload: payload,
      );
      try {
        await BackupContainerCodec.decode(container, password: 'secret-pw-42');
        fail('expected a rejection');
      } on BackupContainerException catch (error) {
        expect(error.toString(), isNot(contains('secret-pw-42')));
        expect(error.toString(), isNot(contains(password)));
      }
    });
  });

  group('VITTIXENC2 manifest', () {
    test('rejects missing required fields', () async {
      final sha = await sha256Hex(payload);
      final full = manifest(payloadSha256: sha).toJson();
      for (final required in full.keys.toList()) {
        final broken = Map<String, Object?>.from(full)..remove(required);
        final text = json.encode(broken);
        expect(
          () => BackupManifest.parse(text, headerKdfParameters: kdfLight),
          throwsA(isA<BackupContainerException>()),
          reason: 'missing "$required" must be rejected',
        );
      }
    });

    test('rejects an unsupported manifest version', () async {
      final sha = await sha256Hex(payload);
      final manifestJson = manifest(payloadSha256: sha).toJson()
        ..['manifest_version'] = 2;
      expect(
        () => BackupManifest.parse(
          json.encode(manifestJson),
          headerKdfParameters: kdfLight,
        ),
        throwsA(
          isA<BackupContainerException>().having(
            (e) => e.message,
            'message',
            contains('manifest version'),
          ),
        ),
      );
    });

    test('rejects an unsupported payload type', () async {
      final sha = await sha256Hex(payload);
      final manifestJson = manifest(payloadSha256: sha).toJson()
        ..['payload_type'] = 'pdf';
      expect(
        () => BackupManifest.parse(
          json.encode(manifestJson),
          headerKdfParameters: kdfLight,
        ),
        throwsA(
          isA<BackupContainerException>().having(
            (e) => e.message,
            'message',
            contains('payload type'),
          ),
        ),
      );
    });

    test('rejects a header/manifest KDF mismatch', () async {
      final sha = await sha256Hex(payload);
      final manifestJson = manifest(payloadSha256: sha).toJson();
      expect(
        () => BackupManifest.parse(
          json.encode(manifestJson),
          headerKdfParameters: BackupKdfParameters.fallbackPbkdf2,
        ),
        throwsA(
          isA<BackupContainerException>().having(
            (e) => e.message,
            'message',
            contains('KDF mismatch'),
          ),
        ),
      );
    });

    test('rejects a checksum that does not match the payload', () async {
      final container = await buildContainer(
        password: password,
        kdfParameters: kdfLight,
        manifestJson: manifest(payloadSha256: '0' * 64).toJson(),
        payload: payload,
      );
      await expectLater(
        BackupContainerCodec.decode(container, password: password),
        throwsA(
          isA<BackupContainerException>().having(
            (e) => e.message,
            'message',
            contains('checksum'),
          ),
        ),
      );
    });

    test('rejects malformed JSON', () async {
      expect(
        () => BackupManifest.parse('{not json', headerKdfParameters: kdfLight),
        throwsA(isA<BackupContainerException>()),
      );
    });
  });

  group('password normalization policy (ratified M1.2 closure)', () {
    test('ASCII passwords round-trip', () async {
      final sha = await sha256Hex(payload);
      final container = await BackupContainerCodec.encode(
        password: 'simple ascii 123',
        kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        manifest: manifest(
          payloadSha256: sha,
          kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        ),
        payload: payload,
      );
      final decoded = await BackupContainerCodec.decode(
        container,
        password: 'simple ascii 123',
      );
      expect(decoded.payload, equals(payload));
    });

    test(
      'non-ASCII and precomposed passwords round-trip byte-identically',
      () async {
        // Precomposed U+00E9 (é) and CJK — the exact same string must derive
        // the same key at create and restore time.
        const precomposed = 'café 密码';
        final sha = await sha256Hex(payload);
        final container = await BackupContainerCodec.encode(
          password: precomposed,
          kdfParameters: BackupKdfParameters.fallbackPbkdf2,
          manifest: manifest(
            payloadSha256: sha,
            kdfParameters: BackupKdfParameters.fallbackPbkdf2,
          ),
          payload: payload,
        );
        final decoded = await BackupContainerCodec.decode(
          container,
          password: precomposed,
        );
        expect(decoded.payload, equals(payload));
      },
    );

    test('decomposed and precomposed equivalents derive different keys '
        '(documented identity-policy consequence)', () async {
      const precomposed = 'café'; // 'e\u0301' collapsed to \u00E9
      const decomposed = 'cafe\u0301'; // 'e' + combining acute
      expect(precomposed.codeUnits.length, isNot(decomposed.codeUnits.length));

      final sha = await sha256Hex(payload);
      final container = await BackupContainerCodec.encode(
        password: precomposed,
        kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        manifest: manifest(
          payloadSha256: sha,
          kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        ),
        payload: payload,
      );
      // Restoring with the visually identical decomposed form fails closed.
      await expectLater(
        BackupContainerCodec.decode(container, password: decomposed),
        throwsA(
          isA<BackupContainerException>().having(
            (e) => e.message,
            'message',
            'Wrong password or corrupted backup.',
          ),
        ),
      );
      // And the exact original input still restores.
      final decoded = await BackupContainerCodec.decode(
        container,
        password: precomposed,
      );
      expect(decoded.payload, equals(payload));
    });

    test(
      'identity normalization is applied identically at create and restore',
      () async {
        expect(
          BackupContainerCodec.normalizePassword('caf\u00E9'),
          'caf\u00E9',
        );
        expect(
          BackupContainerCodec.normalizePassword('cafe\u0301'),
          'cafe\u0301',
        );
      },
    );

    test('VITTIXENC1 keeps raw UTF-8 password handling', () async {
      // v1 is frozen: raw UTF-8 bytes, no normalization — including for
      // non-ASCII and decomposed passwords.
      const decomposed = 'cafe\u0301 密码';
      final v1 = await BackupService.encryptBytes(
        List<int>.filled(64, 7),
        decomposed,
      );
      final back = await BackupService.decryptBytes(v1, decomposed);
      expect(back, everyElement(7));
    });
  });

  group('benchmark reference (desktop, NOT a device gate)', () {
    test('Argon2id provisional parameters derive a 32-byte key', () async {
      final watch = Stopwatch()..start();
      final key =
          await Argon2id(
            parallelism: 2,
            memory: 65536,
            iterations: 3,
            hashLength: 32,
          ).deriveKey(
            secretKey: SecretKey(utf8.encode('benchmark password')),
            nonce: Uint8List.fromList(List.filled(16, 1)),
          );
      watch.stop();
      final bytes = await key.extractBytes();
      expect(bytes.length, 32);
      // Desktop reference measurement; the device-level gate (<= ~5 s,
      // <= ~128 MiB) is evaluated on low-end Android hardware per M1.0 §7.4
      // and remains open.
      // ignore: avoid_print
      print(
        'Argon2id(p=2, m=64MiB, t=3) derivation on desktop: '
        '${watch.elapsedMilliseconds} ms',
      );
    });
  });
}
