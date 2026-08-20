import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'models.dart';

/// Compresses image and PDF files.
///
/// Every method writes the result to a new file and never touches the source,
/// unless you pass `deleteOriginal: true`.
class FileCompressor {
  const FileCompressor._();

  /// Image extensions this package accepts as input.
  static const List<String> supportedImageExtensions = [
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.heic',
    '.heif',
  ];

  /// Every extension this package can compress, images and PDF together.
  static List<String> get supportedExtensions => [
        ...supportedImageExtensions,
        '.pdf',
      ];

  /// True when [file] is something this package knows how to compress.
  ///
  /// Use it to filter a picker result before starting a batch.
  static bool canCompress(File file) {
    return supportedExtensions.contains(p.extension(file.path).toLowerCase());
  }

  // ---------------------------------------------------------------------
  // Any file
  // ---------------------------------------------------------------------

  /// Compresses [file] as an image or a PDF, picked from its extension.
  ///
  /// Use this when the file comes from a picker and you do not know the type
  /// up front. Image settings are ignored for a PDF and the other way around.
  ///
  /// Throws [ArgumentError] when the extension is not in
  /// [supportedExtensions].
  static Future<CompressionResult> compress({
    required File file,
    int quality = 80,
    int maxWidth = 1920,
    int maxHeight = 1080,
    ImageFormat? format,
    PdfCompressionLevel pdfCompressionLevel = PdfCompressionLevel.best,
    String? outputPath,
    bool keepExif = false,
    bool skipIfLarger = true,
    bool deleteOriginal = false,
  }) async {
    final extension = p.extension(file.path).toLowerCase();

    if (extension == '.pdf') {
      return compressPdfWithResult(
        file: file,
        compressionLevel: pdfCompressionLevel,
        outputPath: outputPath,
        skipIfLarger: skipIfLarger,
        deleteOriginal: deleteOriginal,
      );
    }

    if (supportedImageExtensions.contains(extension)) {
      return compressImageWithResult(
        file: file,
        quality: quality,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        format: format,
        outputPath: outputPath,
        keepExif: keepExif,
        skipIfLarger: skipIfLarger,
        deleteOriginal: deleteOriginal,
      );
    }

    throw ArgumentError.value(
      file.path,
      'file',
      'Cannot compress "$extension". '
          'Supported: ${supportedExtensions.join(', ')}',
    );
  }

  // ---------------------------------------------------------------------
  // Images
  // ---------------------------------------------------------------------

  /// Compresses [file] and returns the compressed image.
  ///
  /// - [quality] runs from 0 to 100. Lower means smaller and blurrier.
  ///   Ignored for [ImageFormat.png], PNG throws nothing away.
  /// - [maxWidth] and [maxHeight] cap the output size. The aspect ratio is
  ///   kept, so the image fits inside the box instead of being stretched.
  /// - [format] sets the output format. Defaults to the format of [file], so
  ///   a `.png` stays a PNG unless you ask for something else.
  /// - [rotate] turns the image clockwise by this many degrees.
  /// - [outputPath] writes the result to that exact path. Missing parent
  ///   folders are created. When omitted the file goes to the temporary
  ///   directory, which the operating system may clear later.
  /// - [keepExif] keeps camera metadata such as orientation and GPS. Applies
  ///   to JPEG and PNG output. WebP output on Apple platforms drops the
  ///   metadata instead of failing.
  /// - [skipIfLarger] keeps the original bytes when compression would make
  ///   the file bigger, which happens with already optimised images. The
  ///   returned result has `wasSkipped` set to true.
  /// - [deleteOriginal] deletes [file] after a successful compression.
  ///
  /// Throws [ArgumentError] when [quality] is outside 0 to 100, when a size
  /// limit is not positive, or when the file is not a supported image.
  /// Throws [FileSystemException] when the file is missing or empty.
  /// Throws [UnsupportedError] when the platform cannot encode [format],
  /// which happens for WebP on macOS and for HEIC on most devices.
  static Future<File> compressImage({
    required File file,
    int quality = 80,
    int maxWidth = 1920,
    int maxHeight = 1080,
    ImageFormat? format,
    int rotate = 0,
    String? outputPath,
    bool keepExif = false,
    bool skipIfLarger = true,
    bool deleteOriginal = false,
  }) async {
    final result = await compressImageWithResult(
      file: file,
      quality: quality,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      format: format,
      rotate: rotate,
      outputPath: outputPath,
      keepExif: keepExif,
      skipIfLarger: skipIfLarger,
      deleteOriginal: deleteOriginal,
    );
    return result.file;
  }

  /// Same as [compressImage] but also reports how much space was saved.
  static Future<CompressionResult> compressImageWithResult({
    required File file,
    int quality = 80,
    int maxWidth = 1920,
    int maxHeight = 1080,
    ImageFormat? format,
    int rotate = 0,
    String? outputPath,
    bool keepExif = false,
    bool skipIfLarger = true,
    bool deleteOriginal = false,
  }) async {
    _checkImageSettings(
        quality: quality, maxWidth: maxWidth, maxHeight: maxHeight);

    final originalSize = await _readSourceSize(file);
    final extension = _checkImageExtension(file);
    final targetFormat = format ?? _formatFromExtension(extension);

    var bytes = await FlutterImageCompress.compressWithFile(
      file.absolute.path,
      quality: quality,
      minWidth: maxWidth,
      minHeight: maxHeight,
      rotate: rotate,
      keepExif: keepExif,
      format: _compressFormatOf(targetFormat),
    );

    if (bytes == null || bytes.isEmpty) {
      throw FileSystemException(
          'Compression failed: the image encoder returned no data', file.path);
    }

    // An already optimised image often comes back bigger than it went in.
    // Handing the caller a larger "compressed" file is never what they want.
    final skipped = skipIfLarger && bytes.length >= originalSize;
    if (skipped) {
      bytes = await file.readAsBytes();
    }

    final destination = outputPath ??
        await _temporaryPath(
          'compressed',
          skipped ? extension : _extensionOf(targetFormat),
        );
    final compressed = await _writeBytes(destination, bytes);

    if (deleteOriginal) {
      await _deleteIfExists(file);
    }

    return CompressionResult(
      file: compressed,
      originalSize: originalSize,
      compressedSize: bytes.length,
      wasSkipped: skipped,
    );
  }

  /// Compresses raw image [bytes] and returns the compressed bytes.
  ///
  /// Nothing is read from or written to disk, so this is the method to use
  /// for an image you downloaded, received from a camera stream, or are
  /// about to upload straight to a server.
  ///
  /// [format] defaults to [ImageFormat.jpg] because raw bytes carry no file
  /// extension to guess from.
  ///
  /// Throws [ArgumentError] for bad settings or empty [bytes].
  /// Throws [FileSystemException] when the encoder returns no data.
  static Future<Uint8List> compressImageBytes({
    required Uint8List bytes,
    int quality = 80,
    int maxWidth = 1920,
    int maxHeight = 1080,
    ImageFormat format = ImageFormat.jpg,
    int rotate = 0,
    bool keepExif = false,
    bool skipIfLarger = true,
  }) async {
    _checkImageSettings(
        quality: quality, maxWidth: maxWidth, maxHeight: maxHeight);

    if (bytes.isEmpty) {
      throw ArgumentError.value(bytes, 'bytes', 'The image data is empty');
    }

    final compressed = await FlutterImageCompress.compressWithList(
      bytes,
      quality: quality,
      minWidth: maxWidth,
      minHeight: maxHeight,
      rotate: rotate,
      keepExif: keepExif,
      format: _compressFormatOf(format),
    );

    if (compressed.isEmpty) {
      throw const FileSystemException(
          'Compression failed: the image encoder returned no data');
    }

    if (skipIfLarger && compressed.length >= bytes.length) {
      return bytes;
    }
    return compressed;
  }

  /// Compresses [file] until it fits inside [targetBytes].
  ///
  /// This is the method for an upload limit. Say the server rejects anything
  /// over 1 MB:
  ///
  /// ```dart
  /// final result = await FileCompressor.compressImageToTargetSize(
  ///   file: photo,
  ///   targetBytes: 1024 * 1024,
  /// );
  /// ```
  ///
  /// It searches for the highest quality that still fits, so the picture
  /// stays as sharp as the limit allows. When even [minQuality] is too big
  /// and [allowDownscale] is on, it halves the dimensions and searches again,
  /// up to [maxDownscaleSteps] times. PNG is lossless, so for PNG output the
  /// downscale is the only thing that shrinks the file.
  ///
  /// Compression runs several times, roughly seven passes plus one per
  /// downscale step, so this is slower than a plain [compressImage]. Run it
  /// off the main path if you are compressing many files.
  ///
  /// If the target cannot be reached the smallest result found is returned
  /// anyway. Check `result.compressedSize` against your limit before trusting
  /// it, and treat a failure to fit as a real case rather than an edge case.
  ///
  /// Throws [ArgumentError] when [targetBytes] is not positive or the quality
  /// range is invalid.
  static Future<CompressionResult> compressImageToTargetSize({
    required File file,
    required int targetBytes,
    int maxWidth = 1920,
    int maxHeight = 1080,
    ImageFormat? format,
    int minQuality = 10,
    int maxQuality = 95,
    bool allowDownscale = true,
    int maxDownscaleSteps = 3,
    String? outputPath,
    bool keepExif = false,
    bool deleteOriginal = false,
  }) async {
    if (targetBytes <= 0) {
      throw ArgumentError.value(
          targetBytes, 'targetBytes', 'targetBytes must be greater than 0');
    }
    if (minQuality < 0 || minQuality > 100) {
      throw ArgumentError.value(
          minQuality, 'minQuality', 'minQuality must be between 0 and 100');
    }
    if (maxQuality < minQuality || maxQuality > 100) {
      throw ArgumentError.value(maxQuality, 'maxQuality',
          'maxQuality must be between minQuality and 100');
    }
    _checkImageSettings(
        quality: minQuality, maxWidth: maxWidth, maxHeight: maxHeight);

    final originalSize = await _readSourceSize(file);
    final extension = _checkImageExtension(file);
    final targetFormat = format ?? _formatFromExtension(extension);
    final sourcePath = file.absolute.path;

    Uint8List? best;
    var width = maxWidth;
    var height = maxHeight;

    // Each round searches the quality range at the current size. If nothing
    // fits, the next round halves the size and searches again.
    for (var step = 0; step <= maxDownscaleSteps; step++) {
      final attempt = await _searchQualityForTarget(
        sourcePath: sourcePath,
        targetBytes: targetBytes,
        width: width,
        height: height,
        minQuality: minQuality,
        maxQuality: maxQuality,
        format: targetFormat,
        keepExif: keepExif,
      );

      // Keep the smallest output seen so far, in case nothing ever fits.
      if (best == null || attempt.length < best.length) {
        best = attempt;
      }
      if (attempt.length <= targetBytes) {
        best = attempt;
        break;
      }
      if (!allowDownscale) break;

      width = (width / 2).round().clamp(1, width);
      height = (height / 2).round().clamp(1, height);
    }

    final bytes = best!;
    final destination = outputPath ??
        await _temporaryPath('compressed', _extensionOf(targetFormat));
    final compressed = await _writeBytes(destination, bytes);

    if (deleteOriginal) {
      await _deleteIfExists(file);
    }

    return CompressionResult(
      file: compressed,
      originalSize: originalSize,
      compressedSize: bytes.length,
    );
  }

  /// Binary searches the quality range for the biggest output under the
  /// target, and returns the smallest output found when nothing fits.
  static Future<Uint8List> _searchQualityForTarget({
    required String sourcePath,
    required int targetBytes,
    required int width,
    required int height,
    required int minQuality,
    required int maxQuality,
    required ImageFormat format,
    required bool keepExif,
  }) async {
    var low = minQuality;
    var high = maxQuality;
    Uint8List? bestUnderTarget;
    Uint8List? smallestSeen;

    while (low <= high) {
      final quality = (low + high) ~/ 2;

      final bytes = await FlutterImageCompress.compressWithFile(
        sourcePath,
        quality: quality,
        minWidth: width,
        minHeight: height,
        keepExif: keepExif,
        format: _compressFormatOf(format),
      );

      if (bytes == null || bytes.isEmpty) {
        throw FileSystemException(
            'Compression failed: the image encoder returned no data',
            sourcePath);
      }

      if (smallestSeen == null || bytes.length < smallestSeen.length) {
        smallestSeen = bytes;
      }

      if (bytes.length <= targetBytes) {
        // It fits. Remember it and try to keep more quality.
        bestUnderTarget = bytes;
        low = quality + 1;
      } else {
        high = quality - 1;
      }
    }

    return bestUnderTarget ?? smallestSeen!;
  }

  // ---------------------------------------------------------------------
  // PDF
  // ---------------------------------------------------------------------

  /// Compresses the PDF at [file] and returns the compressed document.
  ///
  /// - [compressionLevel] controls how hard the streams are packed.
  /// - [removeMetadata] clears the title, author, subject, keywords, creator
  ///   and producer fields. Saves a little space and stops the document
  ///   carrying the name of whoever made it.
  /// - [outputPath] writes the result to that exact path. Missing parent
  ///   folders are created. When omitted the file goes to the temporary
  ///   directory.
  /// - [skipIfLarger] keeps the original bytes when compression would make
  ///   the file bigger.
  /// - [deleteOriginal] deletes [file] after a successful compression.
  ///
  /// Throws [ArgumentError] when the file is not a `.pdf`.
  /// Throws [FileSystemException] when the file is missing, empty, or cannot
  /// be read as a PDF document.
  static Future<File> compressPdf({
    required File file,
    PdfCompressionLevel compressionLevel = PdfCompressionLevel.best,
    bool removeMetadata = false,
    String? outputPath,
    bool skipIfLarger = true,
    bool deleteOriginal = false,
  }) async {
    final result = await compressPdfWithResult(
      file: file,
      compressionLevel: compressionLevel,
      removeMetadata: removeMetadata,
      outputPath: outputPath,
      skipIfLarger: skipIfLarger,
      deleteOriginal: deleteOriginal,
    );
    return result.file;
  }

  /// Same as [compressPdf] but also reports how much space was saved.
  static Future<CompressionResult> compressPdfWithResult({
    required File file,
    PdfCompressionLevel compressionLevel = PdfCompressionLevel.best,
    bool removeMetadata = false,
    String? outputPath,
    bool skipIfLarger = true,
    bool deleteOriginal = false,
  }) async {
    final originalSize = await _readSourceSize(file);

    final extension = p.extension(file.path).toLowerCase();
    if (extension != '.pdf') {
      throw ArgumentError.value(
        file.path,
        'file',
        'Invalid file format: expected .pdf, got "$extension"',
      );
    }

    final sourceBytes = await file.readAsBytes();
    var bytes = await compressPdfBytes(
      bytes: sourceBytes,
      compressionLevel: compressionLevel,
      removeMetadata: removeMetadata,
      skipIfLarger: skipIfLarger,
    );

    final skipped = identical(bytes, sourceBytes);

    final destination =
        outputPath ?? await _temporaryPath('compressed', '.pdf');
    final compressed = await _writeBytes(destination, bytes);

    if (deleteOriginal) {
      await _deleteIfExists(file);
    }

    return CompressionResult(
      file: compressed,
      originalSize: originalSize,
      compressedSize: bytes.length,
      wasSkipped: skipped,
    );
  }

  /// Compresses raw PDF [bytes] and returns the compressed bytes.
  ///
  /// Nothing is read from or written to disk. Use it for a document you
  /// generated in memory or downloaded and are about to upload again.
  ///
  /// When [skipIfLarger] is on and compression would grow the document, the
  /// exact [bytes] instance you passed in is returned.
  ///
  /// Throws [ArgumentError] when [bytes] is empty.
  /// Throws [FileSystemException] when the data is not a readable PDF.
  static Future<Uint8List> compressPdfBytes({
    required Uint8List bytes,
    PdfCompressionLevel compressionLevel = PdfCompressionLevel.best,
    bool removeMetadata = false,
    bool skipIfLarger = true,
  }) async {
    if (bytes.isEmpty) {
      throw ArgumentError.value(bytes, 'bytes', 'The PDF data is empty');
    }

    sf.PdfDocument? document;
    try {
      // Syncfusion throws a plain ArgumentError on a damaged file. Turn it
      // into a FileSystemException so callers only handle file errors here.
      try {
        document = sf.PdfDocument(inputBytes: bytes);
      } catch (error) {
        throw const FileSystemException(
            'The data is not a readable PDF document');
      }

      if (document.pages.count == 0) {
        throw const FileSystemException('The PDF document has no pages');
      }

      document.compressionLevel = _pdfLevelOf(compressionLevel);

      if (removeMetadata) {
        final info = document.documentInformation;
        info.title = '';
        info.author = '';
        info.subject = '';
        info.keywords = '';
        info.creator = '';
        info.producer = '';
      }

      final compressed = Uint8List.fromList(await document.save());

      if (compressed.isEmpty) {
        throw const FileSystemException(
            'Compression failed: the document saved as empty');
      }

      if (skipIfLarger && compressed.length >= bytes.length) {
        return bytes;
      }
      return compressed;
    } finally {
      document?.dispose();
    }
  }

  // ---------------------------------------------------------------------
  // Batch
  // ---------------------------------------------------------------------

  /// Compresses every file in [files], one after another.
  ///
  /// Each file is routed to the image or the PDF compressor by its extension,
  /// the same way [compress] does it. This is what you want after a
  /// multi-file picker.
  ///
  /// [onProgress] is called once per finished file, so a progress bar can
  /// follow along:
  ///
  /// ```dart
  /// final batch = await FileCompressor.compressBatch(
  ///   files: picked,
  ///   outputDirectory: cacheDir.path,
  ///   onProgress: (progress) => setState(() => _done = progress.fraction),
  /// );
  /// print('Saved ${formatBytes(batch.totalSavedBytes)}');
  /// ```
  ///
  /// - [outputDirectory] puts every output in that folder, keeping the source
  ///   file name. Without it each output lands in the temporary directory
  ///   under a generated name.
  /// - [continueOnError] keeps going when one file fails and collects the
  ///   error in `failures`. Turn it off to stop at the first bad file, which
  ///   then throws.
  ///
  /// Files are processed in order rather than all at once, because the image
  /// encoders are native and running many at the same time is a good way to
  /// run a phone out of memory.
  static Future<BatchCompressionResult> compressBatch({
    required List<File> files,
    int quality = 80,
    int maxWidth = 1920,
    int maxHeight = 1080,
    ImageFormat? format,
    PdfCompressionLevel pdfCompressionLevel = PdfCompressionLevel.best,
    String? outputDirectory,
    bool keepExif = false,
    bool skipIfLarger = true,
    bool deleteOriginal = false,
    bool continueOnError = true,
    void Function(BatchProgress progress)? onProgress,
  }) async {
    final successes = <CompressionResult>[];
    final failures = <CompressionFailure>[];

    for (final file in files) {
      CompressionResult? result;

      try {
        result = await compress(
          file: file,
          quality: quality,
          maxWidth: maxWidth,
          maxHeight: maxHeight,
          format: format,
          pdfCompressionLevel: pdfCompressionLevel,
          outputPath: _batchOutputPath(file, outputDirectory, format),
          keepExif: keepExif,
          skipIfLarger: skipIfLarger,
          deleteOriginal: deleteOriginal,
        );
        successes.add(result);
      } catch (error) {
        if (!continueOnError) rethrow;
        failures.add(CompressionFailure(file: file, error: error));
      }

      onProgress?.call(BatchProgress(
        completed: successes.length + failures.length,
        total: files.length,
        file: file,
        result: result,
      ));
    }

    return BatchCompressionResult(successes: successes, failures: failures);
  }

  /// Builds the output path for one batch item, keeping the source name.
  static String? _batchOutputPath(
    File file,
    String? outputDirectory,
    ImageFormat? format,
  ) {
    if (outputDirectory == null) return null;

    final extension = p.extension(file.path).toLowerCase();
    final name = p.basenameWithoutExtension(file.path);
    final outputExtension = (format != null && extension != '.pdf')
        ? _extensionOf(format)
        : extension;

    return p.join(outputDirectory, '$name$outputExtension');
  }

  // ---------------------------------------------------------------------
  // Shared helpers
  // ---------------------------------------------------------------------

  static void _checkImageSettings({
    required int quality,
    required int maxWidth,
    required int maxHeight,
  }) {
    if (quality < 0 || quality > 100) {
      throw ArgumentError.value(
          quality, 'quality', 'Quality must be between 0 and 100');
    }
    if (maxWidth <= 0) {
      throw ArgumentError.value(
          maxWidth, 'maxWidth', 'maxWidth must be greater than 0');
    }
    if (maxHeight <= 0) {
      throw ArgumentError.value(
          maxHeight, 'maxHeight', 'maxHeight must be greater than 0');
    }
  }

  /// Returns the lower case extension of an image file we can handle.
  static String _checkImageExtension(File file) {
    final extension = p.extension(file.path).toLowerCase();
    if (!supportedImageExtensions.contains(extension)) {
      throw ArgumentError.value(
        file.path,
        'file',
        'Unsupported image format "$extension". '
            'Supported formats: ${supportedImageExtensions.join(', ')}',
      );
    }
    return extension;
  }

  /// Checks the source file exists and is not empty, then returns its size.
  static Future<int> _readSourceSize(File file) async {
    if (!await file.exists()) {
      throw FileSystemException('File does not exist', file.path);
    }
    final size = await file.length();
    if (size == 0) {
      throw FileSystemException('File is empty', file.path);
    }
    return size;
  }

  /// Builds a unique path inside the temporary directory.
  static Future<String> _temporaryPath(String prefix, String extension) async {
    final directory = await getTemporaryDirectory();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    return p.join(directory.path, '${prefix}_$stamp$extension');
  }

  /// Writes [bytes] to [destination], creating the parent folder if needed.
  static Future<File> _writeBytes(String destination, Uint8List bytes) async {
    final output = File(destination);
    await output.parent.create(recursive: true);
    return output.writeAsBytes(bytes, flush: true);
  }

  static Future<void> _deleteIfExists(File file) async {
    if (await file.exists()) {
      await file.delete();
    }
  }

  static ImageFormat _formatFromExtension(String extension) {
    switch (extension) {
      case '.png':
        return ImageFormat.png;
      case '.webp':
        return ImageFormat.webp;
      case '.heic':
      case '.heif':
        return ImageFormat.heic;
      default:
        return ImageFormat.jpg;
    }
  }

  static String _extensionOf(ImageFormat format) {
    switch (format) {
      case ImageFormat.jpg:
        return '.jpg';
      case ImageFormat.png:
        return '.png';
      case ImageFormat.webp:
        return '.webp';
      case ImageFormat.heic:
        return '.heic';
    }
  }

  static CompressFormat _compressFormatOf(ImageFormat format) {
    switch (format) {
      case ImageFormat.jpg:
        return CompressFormat.jpeg;
      case ImageFormat.png:
        return CompressFormat.png;
      case ImageFormat.webp:
        return CompressFormat.webp;
      case ImageFormat.heic:
        return CompressFormat.heic;
    }
  }

  static sf.PdfCompressionLevel _pdfLevelOf(PdfCompressionLevel level) {
    switch (level) {
      case PdfCompressionLevel.none:
        return sf.PdfCompressionLevel.none;
      case PdfCompressionLevel.normal:
        return sf.PdfCompressionLevel.normal;
      case PdfCompressionLevel.best:
        return sf.PdfCompressionLevel.best;
    }
  }
}
