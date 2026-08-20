# Contributing to File Compression Plus

Thanks for taking the time. This package is maintained by
[Tisankan Jeyakumar](https://tisankan.dev) and is **open to contributors**.

**Want to help? Email [hello@tisankan.dev](mailto:hello@tisankan.dev)** and say
what you would like to work on. First time open source contributors are
welcome, and I am happy to walk you through the first pull request.

## Where help is needed

| Area | What is needed | Difficulty |
| --- | --- | --- |
| Windows image support | Wire up a Windows encoder so images work there, not only PDFs | Hard |
| Web support | A `dart:io` free code path so the package runs on Flutter web | Hard |
| PDF image downsampling | Re-encode images embedded inside a PDF for much bigger savings | Hard |
| Integration tests | Device tests for the image paths unit tests cannot reach | Medium |
| Benchmarks | Real compression time and output size numbers per platform | Medium |
| Recipes | More worked examples in `doc/RECIPES.md` | Easy |
| Documentation | Fixes, clarifications, translations | Easy |

Pick one of these, or open an issue with your own idea first so we do not both
build the same thing.

## Reporting a bug

Open an issue at
[github.com/Tisankan-dev/file_compression_plus/issues](https://github.com/Tisankan-dev/file_compression_plus/issues)
and include:

1. The package version and the output of `flutter doctor -v`
2. The platform you saw it on, and whether it works on any other platform
3. A short code sample that reproduces it
4. What you expected, and what actually happened
5. The full error and stack trace

A sample file helps a lot when the problem is a specific image or PDF, as long
as it holds nothing private.

## Setting up

```bash
git clone git@github.com:Tisankan-dev/file_compression_plus.git
cd file_compression_plus
flutter pub get

cd example
flutter pub get
```

## Before you open a pull request

All four must pass. The CI workflow runs the same checks, so a failure here is
a failure there.

```bash
flutter analyze                 # package, must be clean
dart format --output=none --set-exit-if-changed .
flutter test                    # all tests must pass
cd example && flutter analyze   # example, must be clean
```

To check the pub.dev score before a release:

```bash
dart pub global activate pana
dart pub global run pana .
```

## Code style

The house style is plain and readable over clever. A developer who joined
yesterday should be able to follow it.

- Function names say what they do. `compressImageToTargetSize`, not
  `processImage`.
- Small functions that do one thing. If it needs a paragraph to explain, split
  it.
- No magic numbers. Name the constant.
- No clever one liners. A named loop beats a long chain of `reduce` and `map`.
- No abstractions before they are needed. Three similar lines beat a generic.
- Comments explain **why**, never what. The code says what.
- Validate arguments once, at the entry point. Do not re-check downstream.
- Match the style of the file you are editing.

## Testing

Image compression calls the native platform encoders, so it **cannot** run in
a plain `flutter test` process. It throws `UnimplementedError` there. Only add
unit tests for paths that fail before reaching the encoder: argument checks,
extension checks, file existence.

PDF compression is pure Dart and does run in tests, but `path_provider` needs
mocking. See the top of `test/file_compression_plus_test.dart`.

Do not commit binary test fixtures. Generate them at run time, the way the
sample PDF is generated in the test file. A committed fixture rots quietly and
nobody notices the suite has been failing for months.

## Commit messages

Lowercase imperative subject, `type(scope): what changed`. The body explains
why, not what. No emojis. Plain English, short sentences.

```
fix(pdf): keep the original when compression grows the file

Compressing an already compressed PDF a second time made it bigger, and the
caller had no way to tell. skipIfLarger now returns the original bytes with
wasSkipped set.
```

## Releasing

Maintainer only.

1. Update `version` in `pubspec.yaml`
2. Add the entry at the top of `CHANGELOG.md`
3. Run every check above, plus `pana`
4. `flutter pub publish --dry-run`
5. Tag the release and push
6. `flutter pub publish`

## Code of conduct

Be decent to each other. Review the code, never the person. Anything abusive
gets the contributor removed, no discussion.

## Licence

Contributions are accepted under the MIT licence that covers this project.
