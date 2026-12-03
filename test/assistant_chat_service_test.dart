import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/data/assistant_chat_service.dart';

void main(){
 test('includes recent turns with role names in order',(){
 final turns=AssistantChatService.contextTurns([const MapEntry(true,'Hello'),const MapEntry(false,'Hi'),const MapEntry(true,'Follow up')]);
 expect(turns,[{'role':'user','text':'Hello'},{'role':'assistant','text':'Hi'},{'role':'user','text':'Follow up'}]);
 });
 test('bounds history and drops leading assistant messages',(){
 final turns=AssistantChatService.contextTurns(List.generate(21,(i)=>MapEntry(i.isEven,'message $i')));
 expect(turns.length,lessThanOrEqualTo(12));
 expect(turns.first['role'],'user');
 expect(turns.last['text'],'message 20');
 });
 test('does not send oversized historical messages',(){
 final turns=AssistantChatService.contextTurns([MapEntry(true,List.filled(5000,'x').join()),const MapEntry(false,'Reply'),const MapEntry(true,'New question')]);
 expect(turns,[{'role':'user','text':'New question'}]);
 });
}
