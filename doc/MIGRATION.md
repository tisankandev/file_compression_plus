# Migration guide

## 0.0.x to 1.0.0

**Read this first if you are on 0.0.5 or older.** Those versions declared the
package as a Flutter plugin in `pubspec.yaml`, naming plugin classes that were
never written:

```
The plugin `file_compression_plus` doesn't have a main class defined in
.../android/src/main/java/com/tisankan/file_compression_plus/FileCompressionPlusPlugin.java
or .../android/src/main/kotlin/com/tisankan/file_compression_plus/FileCompressionPlusPlugin.kt.
```

If you saw that, upgrading to 1.0.0 fixes it. This is a plain Dart package. It
never needed plugin registration.

```yaml
dependencies:
  file_compression_plus: ^1.0.0
```

Then:

```bash
flutter clean
flutter pub get
```

### Nothing you were calling has changed

`compressImage` and `compressPdf` keep the same names, the same required
arguments, and the same return type. Existing code compiles as it is.

```dart
// Works exactly the same on 1.0.0.
final compressed = await FileCompressor.compressImage(
  file: photo,
  quality: 70,
  maxWidth: 1280,
  maxHeight: 720,
  format: ImageFormat.jpg,
);
```

### One behaviour change to know about

`skipIfLarger` is new and defaults to **true**. If compression would make a
file bigger, which happens with already optimised images and PDFs, you now get
the original bytes back instead of a larger file.

```dart
final result = await FileCompressor.compressImageWithResult(file: photo);

if (result.wasSkipped) {
  // The original was already smaller. Nothing was thrown away.
}
```

To keep the old behaviour of always writing the encoder output:

```dart
await FileCompressor.compressImage(file: photo, skipIfLarger: false);
```

### Requirements moved up

| | 0.0.5 | 1.0.0 |
| --- | --- | --- |
| Dart SDK | 3.0.0 | 3.6.0 |
| Flutter | 3.0.0 | 3.27.0 |
| `syncfusion_flutter_pdf` | 28.2.7 | 34.2.4 |
| `flutter_image_compress` | 2.4.0 | 2.5.1 |

### Errors are more specific

A damaged PDF used to throw a generic `Exception('Invalid PDF file format')`
that hid the real cause. It now throws a `FileSystemException` carrying the
file path.

```dart
// Before
try {
  await FileCompressor.compressPdf(file: doc);
} catch (e) {
  // Exception: Invalid PDF file format
}

// After
try {
  await FileCompressor.compressPdf(file: doc);
} on FileSystemException catch (e) {
  print(e.message); // The file is not a readable PDF document
  print(e.path);    // /path/to/doc.pdf
}
```

If you were matching on the old message string, switch to catching
`FileSystemException`.

### The package no longer prints

0.0.5 called `print` on every error before rethrowing. That noise is gone. If
you relied on seeing it in the console, catch the error and log it yourself.

### New things worth adopting

| You had to | Now you can |
| --- | --- |
| Guess a quality number to fit an upload limit | `compressImageToTargetSize(targetBytes: 1024 * 1024)` |
| Loop over files yourself | `compressBatch(files: ..., onProgress: ...)` |
| Write a temp file to compress bytes | `compressImageBytes(bytes: ...)` |
| Compare file lengths by hand | `result.savedPercentage`, `result.readableCompressedSize` |
| Check the extension yourself | `FileCompressor.canCompress(file)` or `compress(file: ...)` |
| Write your own byte formatter | `formatBytes(2517000)` gives `2.4 MB` |

See the [recipes](RECIPES.md) for worked examples.

## Questions

Open an issue at
[github.com/Tisankan-dev/file_compression_plus/issues](https://github.com/Tisankan-dev/file_compression_plus/issues)
or email [hello@tisankan.dev](mailto:hello@tisankan.dev).
