/// Compress images and PDF files with a small, predictable API.
///
/// Image compression uses the platform image encoders and works on Android,
/// iOS, macOS, and Linux with `flutter_image_compress_linux`. PDF compression
/// is pure Dart and works on every platform with `dart:io`, Windows included.
///
/// The usual call is one line:
///
/// ```dart
/// final smaller = await FileCompressor.compressImage(file: photo);
/// ```
library;

export 'src/file_compressor.dart';
export 'src/models.dart';
