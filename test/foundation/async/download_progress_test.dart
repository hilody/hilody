import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/download_progress.dart';

void main() {
  test('no fraction while the total is unknown or zero', () {
    expect(const DownloadProgress.downloading(5, null).fraction, isNull);
    expect(const DownloadProgress.downloading(5, 0).fraction, isNull);
    expect(const DownloadProgress.waiting().fraction, isNull);
  });

  test('more than the total is still 1', () {
    expect(const DownloadProgress.downloading(5, 10).fraction, 0.5);
    expect(const DownloadProgress.downloading(15, 10).fraction, 1);
  });

  test('installing cannot be cancelled', () {
    expect(const DownloadProgress.waiting().canCancel, isTrue);
    expect(const DownloadProgress.downloading(1, 2).canCancel, isTrue);
    expect(const DownloadProgress.installing().canCancel, isFalse);
  });

  test('equal by stage, received and total', () {
    expect(
      DownloadProgress.downloading(1, 2),
      DownloadProgress.downloading(1, 2),
    );
    expect(
      const DownloadProgress.downloading(1, 2),
      isNot(const DownloadProgress.downloading(1, 3)),
    );
  });
}
