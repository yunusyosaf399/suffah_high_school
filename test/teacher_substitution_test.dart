import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/data/teacher_substitution_repository.dart';
void main(){
 test('availability excludes absent staff, existing classes and overlapping coverage',(){
  final p={'staffId':'absent','startMinute':480,'endMinute':520};
  final ids=availableSubstitutes(period:p,teachers:['absent','away','busy','cover','free'],
    absent:{'absent','away'},scheduled:[{'staffId':'busy','startMinute':500,'endMinute':550}],
    covers:[{'substituteId':'cover','startMinute':470,'endMinute':500}]);
  expect(ids,['free']);
 });
 test('adjacent periods do not overlap',(){
  expect(substitutionOverlap({'startMinute':480,'endMinute':520},{'startMinute':520,'endMinute':560}),isFalse);
 });
}
