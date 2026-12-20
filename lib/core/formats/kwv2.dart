import 'dart:typed_data';

/// The magic is authenticated. A transfer cannot be opened as a backup,
/// even if the file is renamed or the first four bytes are edited.
enum ContainerPurpose {
  vault('KWV2'),
  module('KWM1');

  final String magic;
  const ContainerPurpose(this.magic);
}

/// KWV2 uses little-endian integers. The entire 68-byte header is GCM AAD.
/// 0..3 magic, 4 KDF, 5 Argon2 version, 6 lanes, 7 reserved,
/// 8..11 memory in KiB, 12..15 passes, 16..23 revision,
/// 24..39 vault ID, 40..55 salt, 56..67 nonce, then ciphertext and tag.
class Kwv2Container {
  static const headerLength = 68;
  static const tagLength = 16;
  static const moduleBlockSize = 16 * 1024;
  static const moduleLengthSize = 4;

  static int moduleSize(int payloadLength) {
    final size = headerLength + moduleLengthSize + payloadLength + tagLength;
    return ((size + moduleBlockSize - 1) ~/ moduleBlockSize) * moduleBlockSize;
  }

  static const memoryKiB = 65536;
  static const passes = 3;
  static const lanes = 4;
  static const _argon2id = 1;
  static const _argonVersion = 0x13;

  final Uint8List header;
  final Uint8List cipherText;
  final Uint8List tag;

  final ContainerPurpose purpose;

  Kwv2Container._(this.header, this.cipherText, this.tag, this.purpose);

  int get revision => ByteData.sublistView(header).getUint64(16, Endian.little);
  Uint8List get vaultId => header.sublist(24, 40);
  Uint8List get salt => header.sublist(40, 56);
  Uint8List get nonce => header.sublist(56, 68);

  static Uint8List buildHeader({
    ContainerPurpose purpose = ContainerPurpose.vault,
    required int revision,
    required Uint8List vaultId,
    required Uint8List salt,
    required Uint8List nonce,
  }) {
    if (revision < 0 ||
        vaultId.length != 16 ||
        salt.length != 16 ||
        nonce.length != 12) {
      throw ArgumentError('Invalid KWV2 header fields');
    }
    final header = Uint8List(headerLength);
    header.setRange(0, 4, purpose.magic.codeUnits);
    header[4] = _argon2id;
    header[5] = _argonVersion;
    header[6] = lanes;
    final data = ByteData.sublistView(header);
    data.setUint32(8, memoryKiB, Endian.little);
    data.setUint32(12, passes, Endian.little);
    data.setUint64(16, revision, Endian.little);
    header.setRange(24, 40, vaultId);
    header.setRange(40, 56, salt);
    header.setRange(56, 68, nonce);
    return header;
  }

  factory Kwv2Container.parse(
    Uint8List bytes, {
    ContainerPurpose purpose = ContainerPurpose.vault,
  }) {
    if (bytes.length < headerLength + tagLength ||
        String.fromCharCodes(bytes, 0, 4) != purpose.magic) {
      throw const FormatException('Invalid KWV2 container');
    }
    if (purpose == ContainerPurpose.module &&
        bytes.length % moduleBlockSize != 0) {
      throw const FormatException('Invalid module size');
    }
    // Only the defined profile is supported. Never allocate from untrusted sizes.
    final data = ByteData.sublistView(bytes);
    if (bytes[4] != _argon2id ||
        bytes[5] != _argonVersion ||
        bytes[6] != lanes ||
        bytes[7] != 0 ||
        data.getUint32(8, Endian.little) != memoryKiB ||
        data.getUint32(12, Endian.little) != passes ||
        data.getUint64(16, Endian.little) < 0) {
      throw const FormatException('Unsupported KWV2 header');
    }
    final end = bytes.length - tagLength;
    return Kwv2Container._(
      bytes.sublist(0, headerLength),
      bytes.sublist(headerLength, end),
      bytes.sublist(end),
      purpose,
    );
  }
}
