import 'dart:io';

import 'package:file_compression_plus/file_compression_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

// Image compression runs through the platform encoders, so it cannot run in
// a plain `flutter test` process. These tests cover everything that does not
// need a device: argument checks, file checks, batching, and the pure Dart
// PDF path. The example app exercises image compression on a real device.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory workDir;
  late File pdfFile;
  late File pngFile;
  late File emptyFile;

  setUpAll(() async {
    workDir = await Directory.systemTemp.createTemp('fcp_test_');

    // path_provider has no desktop test implementation, so point the
    // temporary directory at our own scratch folder.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async =>
          call.method == 'getTemporaryDirectory' ? workDir.path : null,
    );

    pdfFile = File(p.join(workDir.path, 'sample.pdf'));
    await pdfFile.writeAsBytes(await _buildSamplePdf());

    pngFile = File(p.join(workDir.path, 'sample.png'));
    await pngFile.writeAsBytes(_onePixelPng);

    emptyFile = File(p.join(workDir.path, 'empty.jpg'));
    await emptyFile.writeAsBytes(Uint8List(0));
  });

  tearDownAll(() async {
    if (await workDir.exists()) {
      await workDir.delete(recursive: true);
    }
  });

  group('canCompress', () {
    test('accepts every supported extension', () {
      for (final extension in FileCompressor.supportedExtensions) {
        expect(
          FileCompressor.canCompress(File('a$extension')),
          isTrue,
          reason: extension,
        );
      }
    });

    test('is case insensitive', () {
      expect(FileCompressor.canCompress(File('PHOTO.JPG')), isTrue);
      expect(FileCompressor.canCompress(File('DOC.PDF')), isTrue);
    });

    test('rejects an unknown extension', () {
      expect(FileCompressor.canCompress(File('song.mp3')), isFalse);
      expect(FileCompressor.canCompress(File('archive')), isFalse);
    });

    test('supportedExtensions includes images and pdf', () {
      expect(FileCompressor.supportedExtensions, contains('.pdf'));
      expect(FileCompressor.supportedExtensions, contains('.jpg'));
      expect(FileCompressor.supportedExtensions, contains('.heic'));
    });
  });

  group('compressImage argument checks', () {
    test('rejects quality below 0', () {
      expect(
        () => FileCompressor.compressImage(file: pngFile, quality: -1),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('rejects quality above 100', () {
      expect(
        () => FileCompressor.compressImage(file: pngFile, quality: 101),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('rejects a maxWidth of zero', () {
      expect(
        () => FileCompressor.compressImage(file: pngFile, maxWidth: 0),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('rejects a maxHeight of zero', () {
      expect(
        () => FileCompressor.compressImage(file: pngFile, maxHeight: 0),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('rejects an unsupported extension', () {
      expect(
        () => FileCompressor.compressImage(file: pdfFile),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('rejects a missing file', () {
      expect(
        () => FileCompressor.compressImage(
          file: File(p.join(workDir.path, 'missing.jpg')),
        ),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('rejects an empty file', () {
      expect(
        () => FileCompressor.compressImage(file: emptyFile),
        throwsA(isA<FileSystemException>()),
      );
    });
  });

  group('compressImageBytes argument checks', () {
    test('rejects empty bytes', () {
      expect(
        () => FileCompressor.compressImageBytes(bytes: Uint8List(0)),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('rejects a bad quality', () {
      expect(
        () => FileCompressor.compressImageBytes(
          bytes: _onePixelPng,
          quality: 200,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('compressImageToTargetSize argument checks', () {
    test('rejects a target of zero', () {
      expect(
        () => FileCompressor.compressImageToTargetSize(
          file: pngFile,
          targetBytes: 0,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('rejects a negative target', () {
      expect(
        () => FileCompressor.compressImageToTargetSize(
          file: pngFile,
          targetBytes: -100,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('rejects maxQuality below minQuality', () {
      expect(
        () => FileCompressor.compressImageToTargetSize(
          file: pngFile,
          targetBytes: 1000,
          minQuality: 80,
          maxQuality: 20,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('rejects a minQuality outside 0 to 100', () {
      expect(
        () => FileCompressor.compressImageToTargetSize(
          file: pngFile,
          targetBytes: 1000,
          minQuality: -5,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('compressPdf', () {
    test('writes a readable PDF to the temporary directory', () async {
      final result = await FileCompressor.compressPdf(file: pdfFile);

      expect(await result.exists(), isTrue);
      expect(await result.length(), greaterThan(0));
      expect(p.extension(result.path), equals('.pdf'));

      // The output must still open as a PDF document.
      final reloaded = sf.PdfDocument(inputBytes: await result.readAsBytes());
      expect(reloaded.pages.count, equals(1));
      reloaded.dispose();
    });

    test('writes to outputPath and creates missing folders', () async {
      final target = p.join(workDir.path, 'deep', 'nested', 'custom.pdf');

      final result =
          await FileCompressor.compressPdf(file: pdfFile, outputPath: target);

      expect(result.path, equals(target));
      expect(await result.exists(), isTrue);
    });

    test('every compression level produces a valid file', () async {
      for (final level in PdfCompressionLevel.values) {
        final result = await FileCompressor.compressPdf(
          file: pdfFile,
          compressionLevel: level,
          skipIfLarger: false,
        );

        expect(await result.length(), greaterThan(0), reason: 'level $level');
      }
    });

    test('best level is not larger than no compression', () async {
      final none = await FileCompressor.compressPdf(
        file: pdfFile,
        compressionLevel: PdfCompressionLevel.none,
        skipIfLarger: false,
      );
      final best = await FileCompressor.compressPdf(
        file: pdfFile,
        compressionLevel: PdfCompressionLevel.best,
        skipIfLarger: false,
      );

      expect(await best.length(), lessThanOrEqualTo(await none.length()));
    });

    test('reports the size difference', () async {
      final result = await FileCompressor.compressPdfWithResult(file: pdfFile);

      expect(result.originalSize, equals(await pdfFile.length()));
      expect(result.compressedSize, equals(await result.file.length()));
      expect(
        result.savedBytes,
        equals(result.originalSize - result.compressedSize),
      );
    });

    test('removeMetadata clears the document information', () async {
      final withInfo = File(p.join(workDir.path, 'with_info.pdf'));
      await withInfo.writeAsBytes(await _buildSamplePdf(author: 'Tisankan'));

      final before = sf.PdfDocument(inputBytes: await withInfo.readAsBytes());
      expect(before.documentInformation.author, equals('Tisankan'));
      before.dispose();

      final result = await FileCompressor.compressPdf(
        file: withInfo,
        removeMetadata: true,
        skipIfLarger: false,
      );

      final after = sf.PdfDocument(inputBytes: await result.readAsBytes());
      expect(after.documentInformation.author, isEmpty);
      after.dispose();
    });

    test('skipIfLarger keeps the original when compression does not help',
        () async {
      // Compressing an already compressed document a second time normally
      // grows it. With the flag on, the original bytes must come back.
      final once = await FileCompressor.compressPdf(
        file: pdfFile,
        skipIfLarger: false,
      );
      final twice = await FileCompressor.compressPdfWithResult(file: once);

      if (twice.wasSkipped) {
        expect(twice.compressedSize, equals(twice.originalSize));
        expect(twice.savedBytes, equals(0));
      } else {
        expect(twice.compressedSize, lessThan(twice.originalSize));
      }
    });

    test('deletes the original when asked', () async {
      final copy = File(p.join(workDir.path, 'throwaway.pdf'));
      await pdfFile.copy(copy.path);

      await FileCompressor.compressPdf(file: copy, deleteOriginal: true);

      expect(await copy.exists(), isFalse);
    });

    test('keeps the original by default', () async {
      await FileCompressor.compressPdf(file: pdfFile);

      expect(await pdfFile.exists(), isTrue);
    });

    test('rejects a file that is not a PDF', () {
      expect(
        () => FileCompressor.compressPdf(file: pngFile),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('rejects a missing file', () {
      expect(
        () => FileCompressor.compressPdf(
          file: File(p.join(workDir.path, 'missing.pdf')),
        ),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('rejects an empty file', () async {
      final empty = File(p.join(workDir.path, 'empty.pdf'));
      await empty.writeAsBytes(Uint8List(0));

      expect(
        () => FileCompressor.compressPdf(file: empty),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('rejects a damaged PDF', () async {
      final damaged = File(p.join(workDir.path, 'damaged.pdf'));
      await damaged.writeAsString('this is not a pdf');

      expect(
        () => FileCompressor.compressPdf(file: damaged),
        throwsA(isA<FileSystemException>()),
      );
    });
  });

  group('compressPdfBytes', () {
    test('returns readable PDF bytes', () async {
      final source = await pdfFile.readAsBytes();

      final compressed = await FileCompressor.compressPdfBytes(
        bytes: source,
        skipIfLarger: false,
      );

      expect(compressed, isNotEmpty);
      final reloaded = sf.PdfDocument(inputBytes: compressed);
      expect(reloaded.pages.count, equals(1));
      reloaded.dispose();
    });

    test('touches no file on disk', () async {
      final before = workDir.listSync().length;

      await FileCompressor.compressPdfBytes(
        bytes: await pdfFile.readAsBytes(),
        skipIfLarger: false,
      );

      expect(workDir.listSync().length, equals(before));
    });

    test('rejects empty bytes', () {
      expect(
        () => FileCompressor.compressPdfBytes(bytes: Uint8List(0)),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('rejects data that is not a PDF', () {
      expect(
        () => FileCompressor.compressPdfBytes(
          bytes: Uint8List.fromList('definitely not a pdf'.codeUnits),
        ),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('returns the exact input instance when it skips', () async {
      final source = await pdfFile.readAsBytes();
      final once = await FileCompressor.compressPdfBytes(
        bytes: source,
        skipIfLarger: false,
      );

      final twice = await FileCompressor.compressPdfBytes(bytes: once);

      // Either it shrank again, or it handed back the same instance.
      expect(
        identical(twice, once) || twice.length < once.length,
        isTrue,
      );
    });
  });

  group('compress routing', () {
    test('routes a pdf to the PDF compressor', () async {
      final result = await FileCompressor.compress(file: pdfFile);

      expect(p.extension(result.path), equals('.pdf'));
    });

    test('rejects an unsupported extension', () {
      final audio = File(p.join(workDir.path, 'song.mp3'));

      expect(
        () => FileCompressor.compress(file: audio),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('compressBatch', () {
    test('compresses several PDFs and reports totals', () async {
      final files = <File>[];
      for (var i = 0; i < 3; i++) {
        final copy = File(p.join(workDir.path, 'batch_$i.pdf'));
        await copy.writeAsBytes(await pdfFile.readAsBytes());
        files.add(copy);
      }

      final batch = await FileCompressor.compressBatch(
        files: files,
        skipIfLarger: false,
      );

      expect(batch.successes, hasLength(3));
      expect(batch.failures, isEmpty);
      expect(batch.isCompleteSuccess, isTrue);
      expect(batch.totalFiles, equals(3));
      expect(batch.totalOriginalSize, greaterThan(0));
      expect(
        batch.totalSavedBytes,
        equals(batch.totalOriginalSize - batch.totalCompressedSize),
      );
    });

    test('reports progress once per file, in order', () async {
      final files = <File>[];
      for (var i = 0; i < 3; i++) {
        final copy = File(p.join(workDir.path, 'progress_$i.pdf'));
        await copy.writeAsBytes(await pdfFile.readAsBytes());
        files.add(copy);
      }

      final seen = <int>[];
      await FileCompressor.compressBatch(
        files: files,
        onProgress: (progress) {
          seen.add(progress.completed);
          expect(progress.total, equals(3));
        },
      );

      expect(seen, equals([1, 2, 3]));
    });

    test('collects failures and keeps going', () async {
      final good = File(p.join(workDir.path, 'good.pdf'));
      await good.writeAsBytes(await pdfFile.readAsBytes());
      final missing = File(p.join(workDir.path, 'gone.pdf'));
      final unsupported = File(p.join(workDir.path, 'clip.mp4'));

      final batch = await FileCompressor.compressBatch(
        files: [good, missing, unsupported],
      );

      expect(batch.successes, hasLength(1));
      expect(batch.failures, hasLength(2));
      expect(batch.isCompleteSuccess, isFalse);
      expect(batch.failures.first.file.path, equals(missing.path));
    });

    test('stops at the first failure when continueOnError is off', () async {
      final missing = File(p.join(workDir.path, 'gone_again.pdf'));

      expect(
        () => FileCompressor.compressBatch(
          files: [missing],
          continueOnError: false,
        ),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('outputDirectory keeps the source file name', () async {
      final source = File(p.join(workDir.path, 'named_report.pdf'));
      await source.writeAsBytes(await pdfFile.readAsBytes());
      final outDir = p.join(workDir.path, 'batch_out');

      final batch = await FileCompressor.compressBatch(
        files: [source],
        outputDirectory: outDir,
      );

      expect(
        batch.successes.single.path,
        equals(p.join(outDir, 'named_report.pdf')),
      );
    });

    test('an empty list gives an empty result', () async {
      final batch = await FileCompressor.compressBatch(files: []);

      expect(batch.totalFiles, equals(0));
      expect(batch.isCompleteSuccess, isTrue);
      expect(batch.savedPercentage, equals(0));
    });
  });

  group('CompressionResult', () {
    test('reports the saved percentage', () {
      final result = CompressionResult(
        file: File('out.jpg'),
        originalSize: 1000,
        compressedSize: 250,
      );

      expect(result.savedBytes, equals(750));
      expect(result.savedPercentage, closeTo(75, 0.001));
      expect(result.path, equals('out.jpg'));
      expect(result.wasSkipped, isFalse);
    });

    test('reports a negative saving when the output grew', () {
      final result = CompressionResult(
        file: File('out.jpg'),
        originalSize: 100,
        compressedSize: 150,
      );

      expect(result.savedBytes, equals(-50));
      expect(result.savedPercentage, closeTo(-50, 0.001));
    });

    test('does not divide by zero', () {
      final result = CompressionResult(
        file: File('out.jpg'),
        originalSize: 0,
        compressedSize: 0,
      );

      expect(result.savedPercentage, equals(0));
    });

    test('a skipped result saves nothing and says so', () {
      final result = CompressionResult(
        file: File('out.jpg'),
        originalSize: 500,
        compressedSize: 500,
        wasSkipped: true,
      );

      expect(result.savedBytes, equals(0));
      expect(result.toString(), contains('skipped'));
    });

    test('exposes readable sizes', () {
      final result = CompressionResult(
        file: File('out.jpg'),
        originalSize: 2 * 1024 * 1024,
        compressedSize: 512 * 1024,
      );

      expect(result.readableOriginalSize, equals('2.0 MB'));
      expect(result.readableCompressedSize, equals('512.0 KB'));
    });
  });

  group('BatchProgress', () {
    test('reports a fraction and a percentage', () {
      final progress = BatchProgress(
        completed: 3,
        total: 4,
        file: File('a.jpg'),
      );

      expect(progress.fraction, closeTo(0.75, 0.0001));
      expect(progress.percentage, equals(75));
    });

    test('does not divide by zero', () {
      final progress = BatchProgress(
        completed: 0,
        total: 0,
        file: File('a.jpg'),
      );

      expect(progress.fraction, equals(1));
    });
  });

  group('formatBytes', () {
    test('keeps small values in bytes', () {
      expect(formatBytes(0), equals('0 B'));
      expect(formatBytes(900), equals('900 B'));
      expect(formatBytes(1023), equals('1023 B'));
    });

    test('steps up through the units', () {
      expect(formatBytes(1024), equals('1.0 KB'));
      expect(formatBytes(1024 * 1024), equals('1.0 MB'));
      expect(formatBytes(1024 * 1024 * 1024), equals('1.0 GB'));
    });

    test('honours the decimals argument', () {
      expect(formatBytes(1536, decimals: 0), equals('2 KB'));
      expect(formatBytes(1536, decimals: 2), equals('1.50 KB'));
    });

    test('handles negative values', () {
      expect(formatBytes(-2048), equals('-2.0 KB'));
      expect(formatBytes(-100), equals('-100 B'));
    });
  });
}

/// Builds a small but real PDF so the tests do not need a binary fixture.
Future<List<int>> _buildSamplePdf({String? author}) async {
  final document = sf.PdfDocument();
  final page = document.pages.add();

  if (author != null) {
    document.documentInformation.author = author;
  }

  page.graphics.drawString(
    'File Compression Plus test document. ' * 40,
    sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    bounds: const Rect.fromLTWH(0, 0, 500, 700),
  );

  final bytes = await document.save();
  document.dispose();
  return bytes;
}

/// A valid 1x1 transparent PNG, used for extension and argument checks.
final Uint8List _onePixelPng = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);
