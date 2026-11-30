import 'package:flutter_test/flutter_test.dart';
import 'package:suffah_high_school/data/ai_vault.dart';

void main(){
  test('free mode excludes paid and unconfirmed providers',(){
    const data=AiVaultData(providers:{
      'gemini':AiProviderConfig(provider:'gemini',key:'test-only',model:'gemini-3.5-flash-lite',freeAccount:true),
      'openai':AiProviderConfig(provider:'openai',key:'test-only',model:'gpt-5.6-luna',freeAccount:true),
      'groq':AiProviderConfig(provider:'groq',key:'test-only',model:'qwen/qwen3.8-27b'),
      'openrouter':AiProviderConfig(provider:'openrouter',key:'test-only',model:'example/model:free',freeAccount:true),
    });
    expect(data.candidates().map((c)=>c.provider),['gemini','openrouter']);
    expect(data.candidates('openrouter').first.provider,'openrouter');
  });
  test('encrypted vault round trip, unique nonce and tamper rejection',()async{
    final salt=AiVaultCrypto.randomSalt();
    final key=await AiVaultCrypto.derive('example-test-passphrase',salt);
    const data=AiVaultData(providers:{
      'gemini':AiProviderConfig(provider:'gemini',key:'example-secret-test-key',model:'gemini-3.5-flash-lite'),
    });
    final first=await AiVaultCrypto.seal(data,key,salt);
    final second=await AiVaultCrypto.seal(data,key,salt);
    expect(first['nonce'],isNot(second['nonce']));
    expect(first.toString(),isNot(contains('example-secret-test-key')));
    expect((await AiVaultCrypto.open(first,key)).providers['gemini']!.key,'example-secret-test-key');
    await expectLater(AiVaultCrypto.open({...first,'mac':'AAAAAAAAAAAAAAAAAAAAAA=='},key),throwsA(anything));
  },timeout:const Timeout(Duration(minutes:2)));
}
