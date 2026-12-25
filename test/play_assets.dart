// Run explicitly with flutter test test/play_assets.dart.
// Real application widgets, synthetic vault. Never reads a device or user data.
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;
import 'dart:ui' as ui;
import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keywallet_multios/core/crypto/kwv2_crypto.dart';
import 'package:keywallet_multios/core/vault/password_entry.dart';
import 'package:keywallet_multios/core/vault/vault.dart';
import 'package:keywallet_multios/core/vault/vault_node.dart';
import 'package:keywallet_multios/core/vault/vault_repository.dart';
import 'package:keywallet_multios/services/language_service.dart';
import 'package:keywallet_multios/services/settings_service.dart';
import 'package:keywallet_multios/ui/app.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Key extends Fake implements Kwv2Key {
  @override
  void destroy() {}
}

class _Demo extends VaultRepository {
  @override
  Future<bool> exists() async => false;
  @override
  Future<OpenedVault> create(String password) async {
    final vault = Vault.empty();
    vault.root.children.addAll([
      for (final name in ['Personal', 'Studio', 'Travel', 'Archive'])
        VaultNode(
          id: name,
          name: name,
          type: 'group',
          children: [
            for (final item in ['Mailbox', 'Family photos', 'Music library'])
              PasswordEntry(
                name: item,
                login: 'alex@example.org',
                password: 'Example for preview',
                additional: 'Example note',
              ).toNode('$name-$item'),
          ],
        ),
    ]);
    return OpenedVault(vault, (
      id: 'demo',
      revision: 1,
      digest: 'preview',
    ), _Key());
  }
}

// Play requires RGB PNGs for artwork and screenshots, RGBA for launcher icons.
Future<void> saveImage(
  String name,
  ui.Image image, {
  bool alpha = false,
}) async {
  final file = File('build/play-assets/$name.png');
  file.parent.createSync(recursive: true);
  if (alpha) {
    file.writeAsBytesSync(
      (await image.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List(),
    );
    return;
  }
  final rgba = (await image.toByteData())!.buffer.asUint8List();
  final width = image.width, height = image.height;
  final rgb = Uint8List(height * (1 + width * 3));
  int p = 0, q = 0;
  for (int y = 0; y < height; y++) {
    q++;
    for (int x = 0; x < width; x++) {
      rgb[q++] = rgba[p++];
      rgb[q++] = rgba[p++];
      rgb[q++] = rgba[p++];
      if (rgba[p++] != 255) {
        throw StateError('Unexpected transparency in $name');
      }
    }
  }
  final buf = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  Uint8List u32(int n) => (ByteData(4)..setUint32(0, n)).buffer.asUint8List();
  void chunk(String tag, List<int> bytes) {
    final body = Uint8List.fromList([...tag.codeUnits, ...bytes]);
    buf
      ..add(u32(bytes.length))
      ..add(body)
      ..add(u32(getCrc32(body)));
  }

  chunk('IHDR', [...u32(width), ...u32(height), 8, 2, 0, 0, 0]);
  chunk('IDAT', zlib.encode(rgb));
  chunk('IEND', []);
  file.writeAsBytesSync(buf.takeBytes());
}

Future<void> loadFonts() async {
  final fonts = Platform.environment['PLAY_FONTS'] ?? 'C:/Windows/Fonts';
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? 'C:/dev/flutter';
  Future<ByteData> font(String path) async =>
      ByteData.sublistView(await File(path).readAsBytes());
  final roboto = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    roboto.addFont(font('$fonts/Roboto-$weight.ttf'));
  }
  await roboto.load();
  await (FontLoader('MaterialIcons')..addFont(
    font('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'),
  )).load();
}

Future<void> artwork() async {
  final codec = await ui.instantiateImageCodec(
    File('assets/icon/walletwalley.png').readAsBytesSync(),
    targetWidth: 512,
    targetHeight: 512,
  );
  final logo = (await codec.getNextFrame()).image;
  await saveImage('icon', logo, alpha: true);
  final recorder = ui.PictureRecorder();
  final c = Canvas(recorder);
  const rect = Rect.fromLTWH(0, 0, 1024, 500);
  c.drawRect(
    rect,
    Paint()
      ..shader = const RadialGradient(
        center: Alignment(.56, 0),
        radius: .94,
        colors: [Color(0xff155849), Color(0xff0a242b), Color(0xff081921)],
      ).createShader(rect),
  );
  const center = Offset(790, 250);
  for (double r = 178; r < 700; r += 48) {
    c.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = Color.fromARGB(r < 300 ? 42 : 15, 120, 239, 203),
    );
  }
  c.drawImageRect(
    logo,
    const Rect.fromLTWH(0, 0, 512, 512),
    Rect.fromCenter(center: center, width: 320, height: 320),
    Paint()..filterQuality = FilterQuality.high,
  );
  void label(
    String s,
    double y,
    double size,
    int color,
    FontWeight weight, {
    double spacing = 0,
  }) {
    final t = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontFamily: 'Roboto',
          fontWeight: weight,
          fontSize: size,
          letterSpacing: spacing,
          color: Color(color),
        ),
      ),
    )..layout();
    t.paint(c, Offset(76, y));
    t.dispose();
  }

  label('STEPPEFORT LABS', 133, 19, 0xff71e7ba, FontWeight.w500, spacing: 3);
  label('WalletWally', 173, 88, 0xffffffff, FontWeight.bold, spacing: -3);
  label('Your offline password vault', 297, 32, 0xffd0ede7, FontWeight.w400);
  final picture = recorder.endRecording();
  final banner = await picture.toImage(1024, 500);
  await saveImage('feature', banner);
  banner.dispose();
  picture.dispose();
  logo.dispose();
  codec.dispose();
}

void main() {
  testWidgets('Android store images with synthetic data', (tester) async {
    tester.view.devicePixelRatio = 2.5;
    tester.view.physicalSize = const Size(1080, 1920);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final lang = LanguageService();
    await tester.runAsync(() async {
      await loadFonts();
      await artwork();
      await lang.load();
    });
    await lang.setLanguage('en');
    final key = GlobalKey();
    Future<void> shot(String name) async {
      await tester.pumpAndSettle();
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2.5);
        await saveImage(name, image);
        image.dispose();
      });
    }

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: WalletWallyApp(
          languageService: lang,
          settingsService: SettingsService(),
          repository: _Demo(),
        ),
      ),
    );
    await shot('03-create');
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, 'preview-only-local');
    await tester.enterText(fields.last, 'preview-only-local');
    await tap(find.text('Create'));
    await tap(find.byIcon(Icons.chevron_right).first);
    await tap(find.byIcon(Icons.chevron_right).first);
    await shot('01-folders');
    await tap(find.text('Password').first);
    await tester.enterText(fields.at(0), 'Mailbox');
    await tester.enterText(fields.at(1), 'alex@example.org');
    await tap(find.text('Generate'));
    FocusManager.instance.primaryFocus?.unfocus();
    await shot('02-password');
    await tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tap(find.byIcon(Icons.settings_outlined));
    await shot('04-settings');
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
