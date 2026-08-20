# Recipes

Copy and paste solutions for the jobs that actually come up. Every snippet
assumes:

```dart
import 'dart:io';
import 'package:file_compression_plus/file_compression_plus.dart';
```

## Contents

- [Get a photo under an upload limit](#get-a-photo-under-an-upload-limit)
- [Compress before uploading to a server](#compress-before-uploading-to-a-server)
- [Compress a gallery selection with a progress bar](#compress-a-gallery-selection-with-a-progress-bar)
- [Compress an image picked with image_picker](#compress-an-image-picked-with-image_picker)
- [Shrink a PDF before emailing it](#shrink-a-pdf-before-emailing-it)
- [Strip metadata for privacy](#strip-metadata-for-privacy)
- [Make a thumbnail](#make-a-thumbnail)
- [Convert PNG screenshots to JPG](#convert-png-screenshots-to-jpg)
- [Use HEIC where it works, JPEG everywhere else](#use-heic-where-it-works-jpeg-everywhere-else)
- [Save the output somewhere permanent](#save-the-output-somewhere-permanent)
- [Show a before and after summary](#show-a-before-and-after-summary)
- [Compress a downloaded image without touching disk](#compress-a-downloaded-image-without-touching-disk)
- [Handle every error properly](#handle-every-error-properly)

## Get a photo under an upload limit

The single most common requirement. The server rejects anything over 1 MB.

```dart
const limit = 1024 * 1024; // 1 MB

final result = await FileCompressor.compressImageToTargetSize(
  file: photo,
  targetBytes: limit,
);

if (result.compressedSize <= limit) {
  await uploadFile(result.file);
} else {
  showMessage('This photo cannot be made small enough. Try a smaller picture.');
}
```

It keeps the **highest quality that still fits** instead of a guessed number.
Always check the result against your limit, because a very large picture may
not reach the target even at the lowest quality.

## Compress before uploading to a server

```dart
Future<void> uploadPhoto(File photo) async {
  final result = await FileCompressor.compressImageWithResult(
    file: photo,
    quality: 75,
    maxWidth: 1600,
    maxHeight: 1600,
  );

  final request = http.MultipartRequest('POST', uri)
    ..files.add(await http.MultipartFile.fromPath('photo', result.path));

  await request.send();

  // The output lives in the temporary directory. Clean it up yourself.
  if (!result.wasSkipped) {
    await result.file.delete();
  }
}
```

## Compress a gallery selection with a progress bar

```dart
class _UploadPageState extends State<UploadPage> {
  double _progress = 0;
  String _status = '';

  Future<void> _compressAll(List<File> files) async {
    final batch = await FileCompressor.compressBatch(
      files: files,
      quality: 75,
      onProgress: (progress) {
        setState(() {
          _progress = progress.fraction;
          _status = 'Compressing ${progress.completed} of ${progress.total}';
        });
      },
    );

    setState(() {
      _status = 'Saved ${formatBytes(batch.totalSavedBytes)} '
          '(${batch.savedPercentage.toStringAsFixed(0)} percent)';
    });

    for (final failure in batch.failures) {
      debugPrint('${failure.file.path} failed: ${failure.error}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      LinearProgressIndicator(value: _progress),
      Text(_status),
    ]);
  }
}
```

One bad file does not stop the run. It lands in `batch.failures` with the
reason.

## Compress an image picked with image_picker

```dart
final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
if (picked == null) return;

final result = await FileCompressor.compressImageWithResult(
  file: File(picked.path),
  quality: 80,
);

print('${result.readableOriginalSize} to ${result.readableCompressedSize}');
```

For multiple images, feed the whole list straight into a batch:

```dart
final picked = await ImagePicker().pickMultiImage();

final batch = await FileCompressor.compressBatch(
  files: picked.map((image) => File(image.path)).toList(),
);
```

## Shrink a PDF before emailing it

```dart
final result = await FileCompressor.compressPdfWithResult(
  file: document,
  compressionLevel: PdfCompressionLevel.best,
);

if (result.wasSkipped) {
  showMessage('This PDF is already as small as it gets.');
} else {
  showMessage('Saved ${result.savedPercentage.toStringAsFixed(0)} percent.');
}
```

PDF compression packs the document streams. It does **not** re-encode images
already embedded in the PDF, so a document full of large photos will not
shrink much.

## Strip metadata for privacy

A PDF carries the name of whoever created it. Photos carry GPS coordinates.

```dart
// PDF: clear title, author, subject, keywords, creator, producer.
await FileCompressor.compressPdf(file: document, removeMetadata: true);

// Image: keepExif is false by default, which already drops GPS and camera
// data. Only turn it on when you actually want the metadata kept.
await FileCompressor.compressImage(file: photo, keepExif: false);
```

## Make a thumbnail

```dart
final thumbnail = await FileCompressor.compressImage(
  file: photo,
  quality: 60,
  maxWidth: 300,
  maxHeight: 300,
  format: ImageFormat.jpg,
  outputPath: p.join(cacheDir.path, 'thumb_$id.jpg'),
);
```

The aspect ratio is kept, so the image fits inside 300 by 300 rather than being
stretched to it.

## Convert PNG screenshots to JPG

Screenshots are usually PNG, which is lossless and large. If you do not need
transparency, JPG is far smaller.

```dart
final smaller = await FileCompressor.compressImage(
  file: screenshot,
  format: ImageFormat.jpg,
  quality: 85,
);
```

`quality` does nothing on PNG output because PNG throws nothing away. To
shrink a PNG and keep it a PNG, lower `maxWidth` and `maxHeight` instead.

## Use HEIC where it works, JPEG everywhere else

HEIC is around half the size of JPEG, but only iOS 11 and above and Android
API 28 and above with a hardware encoder can write it.

```dart
Future<File> compressSmallest(File photo) async {
  try {
    return await FileCompressor.compressImage(
      file: photo,
      format: ImageFormat.heic,
      quality: 80,
    );
  } on UnsupportedError {
    // This device cannot write HEIC. JPEG works everywhere.
    return FileCompressor.compressImage(
      file: photo,
      format: ImageFormat.jpg,
      quality: 80,
    );
  }
}
```

## Save the output somewhere permanent

Without `outputPath` the result goes to the temporary directory, which the
operating system may clear at any time.

```dart
final documents = await getApplicationDocumentsDirectory();

final saved = await FileCompressor.compressImage(
  file: photo,
  outputPath: p.join(documents.path, 'photos', 'trip.jpg'),
);
```

Missing parent folders are created for you.

## Show a before and after summary

```dart
final result = await FileCompressor.compressImageWithResult(file: photo);

Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text('Before: ${result.readableOriginalSize}'),
    Text('After: ${result.readableCompressedSize}'),
    if (result.wasSkipped)
      const Text('Already as small as it gets')
    else
      Text('Saved ${result.savedPercentage.toStringAsFixed(1)} percent'),
  ],
);
```

For a batch, the totals come off the batch result:

```dart
Text('Saved ${formatBytes(batch.totalSavedBytes)} across '
     '${batch.successes.length} files');
```

## Compress a downloaded image without touching disk

```dart
final response = await http.get(imageUrl);

final smaller = await FileCompressor.compressImageBytes(
  bytes: response.bodyBytes,
  quality: 70,
  maxWidth: 1080,
  maxHeight: 1080,
);

await cache.write(key, smaller);
```

`compressPdfBytes` does the same for PDF data.

## Handle every error properly

```dart
Future<File?> safeCompress(File file) async {
  if (!FileCompressor.canCompress(file)) {
    showMessage('That file type is not supported.');
    return null;
  }

  try {
    final result = await FileCompressor.compress(file: file);
    return result.file;
  } on UnsupportedError {
    showMessage('This device cannot write that image format.');
  } on ArgumentError catch (error) {
    showMessage('Bad settings: ${error.message}');
  } on FileSystemException catch (error) {
    showMessage('Could not read ${error.path}: ${error.message}');
  }
  return null;
}
```

## Something missing?

Open an issue or email [hello@tisankan.dev](mailto:hello@tisankan.dev). Recipe
contributions are very welcome, see [CONTRIBUTING.md](../CONTRIBUTING.md).
