import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:medikit/services/ocr_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('medikit/mlkit_ocr');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory scratch;
  late File photo;
  final variants = <String>[];

  setUp(() async {
    scratch = await Directory.systemTemp.createTemp('medikit_ocr_test_');
    photo = File('${scratch.path}/photo.jpg');
    await photo.writeAsBytes(image.encodeJpg(image.Image(width: 160, height: 300)));
    variants.clear();
  });

  tearDown(() async {
    await const MedicineOcrService().close();
    messenger.setMockMethodCallHandler(channel, null);
    await scratch.delete(recursive: true);
  });

  void mockOcr(String Function(String path) read) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'close') return null;
      expect(call.method, 'read');
      final path = call.arguments['path'] as String;
      if (path != photo.path) variants.add(path);
      expect(File(path).existsSync(), isTrue);
      return read(path);
    });
  }

  test('reintenta con JPEG normalizado si el lector rechaza el original', () async {
    mockOcr((path) {
      if (path == photo.path) throw PlatformException(code: 'ImageError');
      return path.endsWith('/upright.jpg') ? 'ARADOS 100\nL0TE 12345' : '';
    });

    final text = await const MedicineOcrService().recognizePhoto(photo.path);

    expect(text, 'ARADOS 100\nLOTE 12345');
    expect(variants.any((path) => path.contains('rotation_')), isFalse);
    expect(variants.every((path) => !File(path).existsSync()), isTrue);
  });

  test('recupera texto de una foto girada cuando las primeras lecturas están vacías', () async {
    mockOcr((path) => path.endsWith('/rotation_90.jpg') ? 'ARADOS 100' : '');

    final text = await const MedicineOcrService().recognizePhoto(photo.path);

    expect(text, 'ARADOS 100');
    expect(variants.any((path) => path.endsWith('/rotation_90.jpg')), isTrue);
    expect(variants.any((path) => path.endsWith('/rotation_270.jpg')), isFalse);
  });

  test('distingue un fallo del motor de una lectura vacía', () async {
    mockOcr((_) => throw PlatformException(code: 'TextRecognizerError'));

    await expectLater(
      const MedicineOcrService().recognizePhoto(photo.path),
      throwsA(isA<PlatformException>()
          .having((error) => error.code, 'code', 'TextRecognizerError')),
    );
    expect(variants.every((path) => !File(path).existsSync()), isTrue);
  });

  test('un recorte usa el mismo lector ML Kit y conserva el texto devuelto', () async {
    mockOcr((_) => 'EXP 10/2027');
    final text = await const MedicineOcrService().recognizeCrop(photo.path);
    expect(text, 'EXP 10/2027');
  });
}
