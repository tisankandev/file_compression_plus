import 'dart:io';

/// Output formats supported by the image compression methods.
enum ImageFormat {
  /// JPEG. Smallest files of the widely supported formats, no transparency.
  /// Works on every supported platform.
  jpg,

  /// PNG. Lossless, keeps transparency, larger files. `quality` has no effect
  /// on PNG output because nothing is thrown away.
  png,

  /// WebP. Roughly 25 to 30 percent smaller than JPEG at the same quality,
  /// and it keeps transparency.
  ///
  /// Not supported on macOS. Throws [UnsupportedError] there.
  webp,

  /// HEIC. The smallest output of all, around half the size of JPEG.
  ///
  /// Only iOS 11 and above, and Android API 28 and above on devices with a
  /// hardware encoder. Throws [UnsupportedError] everywhere else, so always
  /// wrap it in a try/catch and fall back to [jpg].
  heic,
}

/// How hard the PDF compressor tries to shrink the document.
enum PdfCompressionLevel {
  /// No stream compression. Fastest, largest output.
  none,

  /// Balanced speed and size.
  normal,

  /// Smallest output, slowest.
  best,
}

/// The outcome of one successful compression.
///
/// Use [savedBytes] and [savedPercentage] to report the result to the user,
/// and [wasSkipped] to find out whether compression was actually worth it.
class CompressionResult {
  /// The compressed file on disk.
  final File file;

  /// Size of the source in bytes, before compression.
  final int originalSize;

  /// Size of [file] in bytes, after compression.
  final int compressedSize;

  /// True when compression produced a bigger file and the original was kept
  /// instead. Only possible when `skipIfLarger` is on, which is the default.
  ///
  /// An already optimised JPEG or a heavily compressed PDF often cannot be
  /// made smaller. When this is true, [file] holds the original bytes.
  final bool wasSkipped;

  /// Creates a result. You normally get one back from a compression call.
  const CompressionResult({
    required this.file,
    required this.originalSize,
    required this.compressedSize,
    this.wasSkipped = false,
  });

  /// Path of the compressed file.
  String get path => file.path;

  /// Bytes saved. Zero when the compression was skipped.
  int get savedBytes => originalSize - compressedSize;

  /// Percentage saved, from 0 to 100. Zero when the compression was skipped.
  double get savedPercentage {
    if (originalSize == 0) return 0;
    return (savedBytes / originalSize) * 100;
  }

  /// Human readable size before compression, for example `2.4 MB`.
  String get readableOriginalSize => formatBytes(originalSize);

  /// Human readable size after compression, for example `310.5 KB`.
  String get readableCompressedSize => formatBytes(compressedSize);

  @override
  String toString() {
    if (wasSkipped) {
      return 'CompressionResult(path: $path, skipped: the original was '
          'already smaller at $readableOriginalSize)';
    }
    return 'CompressionResult(path: $path, '
        '$readableOriginalSize -> $readableCompressedSize, '
        'saved ${savedPercentage.toStringAsFixed(1)}%)';
  }
}

/// One file that could not be compressed during a batch run.
class CompressionFailure {
  /// The file that failed.
  final File file;

  /// What went wrong. Usually an [ArgumentError] or a [FileSystemException].
  final Object error;

  /// Creates a failure record.
  const CompressionFailure({required this.file, required this.error});

  @override
  String toString() => 'CompressionFailure(${file.path}: $error)';
}

/// The outcome of a batch compression run.
///
/// A batch never throws for a single bad file when `continueOnError` is on.
/// Check [failures] after the run to see what was skipped and why.
class BatchCompressionResult {
  /// Files that compressed successfully, in the order they were given.
  final List<CompressionResult> successes;

  /// Files that failed, with the reason for each.
  final List<CompressionFailure> failures;

  /// Creates a batch result.
  const BatchCompressionResult({
    required this.successes,
    required this.failures,
  });

  /// Total number of files processed, successful and failed.
  int get totalFiles => successes.length + failures.length;

  /// Combined size of every successfully compressed source file.
  int get totalOriginalSize {
    var total = 0;
    for (final result in successes) {
      total += result.originalSize;
    }
    return total;
  }

  /// Combined size of every compressed output file.
  int get totalCompressedSize {
    var total = 0;
    for (final result in successes) {
      total += result.compressedSize;
    }
    return total;
  }

  /// Combined bytes saved across the whole batch.
  int get totalSavedBytes => totalOriginalSize - totalCompressedSize;

  /// Percentage saved across the whole batch, from 0 to 100.
  double get savedPercentage {
    final original = totalOriginalSize;
    if (original == 0) return 0;
    return (totalSavedBytes / original) * 100;
  }

  /// True when every file was processed without an error.
  bool get isCompleteSuccess => failures.isEmpty;

  @override
  String toString() {
    return 'BatchCompressionResult(${successes.length} ok, '
        '${failures.length} failed, saved '
        '${formatBytes(totalSavedBytes)})';
  }
}

/// Progress of a batch compression run, passed to the `onProgress` callback.
class BatchProgress {
  /// How many files are finished, successful and failed together.
  final int completed;

  /// How many files are in the batch.
  final int total;

  /// The file that was just finished.
  final File file;

  /// The result for [file], or null when that file failed.
  final CompressionResult? result;

  /// Creates a progress update.
  const BatchProgress({
    required this.completed,
    required this.total,
    required this.file,
    this.result,
  });

  /// Progress from 0.0 to 1.0, ready for a `LinearProgressIndicator`.
  double get fraction => total == 0 ? 1 : completed / total;

  /// Progress as a whole percentage, from 0 to 100.
  int get percentage => (fraction * 100).round();

  @override
  String toString() => 'BatchProgress($completed/$total, ${file.path})';
}

/// Formats a byte count the way a user expects to read it.
///
/// ```dart
/// formatBytes(2_517_000); // '2.4 MB'
/// formatBytes(900);       // '900 B'
/// ```
///
/// Uses binary units, so 1 KB is 1024 bytes. [decimals] controls how many
/// digits appear after the point for KB and larger.
String formatBytes(int bytes, {int decimals = 1}) {
  if (bytes.abs() < 1024) return '$bytes B';

  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unitIndex = 0;

  while (value.abs() >= 1024 && unitIndex < units.length - 1) {
    value /= 1024;
    unitIndex++;
  }

  return '${value.toStringAsFixed(decimals)} ${units[unitIndex]}';
}
