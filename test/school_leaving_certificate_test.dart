import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:suffah_high_school/data/school_leaving_certificate.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('birth date in words and invalid dates', () {
    expect(leavingBirthWords('2014-12-21'), 'Twenty-first December two thousand fourteen');
    expect(leavingBirthWords('2000-02-29'), 'Twenty-ninth February two thousand');
    expect(leavingBirthWords('2010-02-30'), '');
    expect(leavingBirthWords(''), '');
    expect(parseLeavingDate('2026-02-29'), isNull);
    expect(leavingDate(DateTime(2026, 12, 10)), '2026-12-10');
  });

  test('all template overlay positions are unique and within the page', () {
    expect(leavingFields.map((f) => f.key).toSet().length, leavingFields.length);
    for (final field in leavingFields) {
      expect(field.x, greaterThan(0));
      expect(field.y, greaterThan(17));
      expect(field.x + field.width, lessThan(1448));
      expect(field.y, lessThan(1024));
    }
  });

  test('generates one landscape PDF with a reference-ratio image and Unicode data', () async {
    // Synthetic background avoids depending on a real student's information.
    final template = Uint8List.fromList(img.encodePng(img.Image(width: 1448, height: 1024)));
    final data = {for (final field in leavingFields) field.key: 'Sample'};
    data['name'] = 'Example Student محمد';
    data['dobWords'] = leavingBirthWords('2014-12-21');
    final bytes = await LeavingCertificatePdf.build(data, template);
    expect(bytes.take(4), [37, 80, 68, 70]);
    expect(RegExp(r'/Type\s*/Page\b').allMatches(String.fromCharCodes(bytes)).length, 1);
  });

  test('rejects a portrait or unrelated aspect ratio background', () async {
    final wrong = Uint8List.fromList(img.encodePng(img.Image(width: 700, height: 1000)));
    await expectLater(LeavingCertificatePdf.build({}, wrong), throwsA(isA<StateError>()));
  });
}
