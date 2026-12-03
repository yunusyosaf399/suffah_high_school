import {test} from 'node:test';
import assert from 'node:assert/strict';
import {allowedProfile,validateAssistantInput,assistant} from '../src/assistant.js';
const profile=(role='parent')=>({role:{stringValue:role},active:{booleanValue:true},permissions:{mapValue:{fields:{ai_assistant:{booleanValue:true}}}}});
test('explicit permission and active account required',()=>{
 assert.equal(allowedProfile(profile(),'parent','owner'),true);
 assert.equal(allowedProfile({...profile(),active:{booleanValue:false}},'parent','owner'),false);
 assert.equal(allowedProfile({...profile(),removed:{booleanValue:true}},'parent','owner'),false);
 assert.equal(allowedProfile({...profile(),permissions:{}},'parent','owner'),false);
 assert.equal(allowedProfile(profile('owner'),'imposter','owner'),false);
 assert.equal(allowedProfile(profile('it_admin'),'it','owner'),false);
});
test('reject client-supplied records, roles, keys and oversized questions',()=>{
 assert.equal(validateAssistantInput({question:' Hello '}),'Hello');
 for(const key of ['records','role','apiKey','provider'])assert.equal(validateAssistantInput({question:'Hello',[key]:'x'}),null);
 assert.equal(validateAssistantInput({question:'x'.repeat(2001)}),null);
});
test('denied profile cannot invoke provider',async()=>{
 const response=await assistant(new Request('https://example.com/v1/assistant/chat',{method:'POST',body:'{}'}),{AI_LIMIT:{limit:async()=>({success:true})},SCHOOL_OWNER_UID:'owner'},{uidFromBearer:()=> 'parent',getDoc:async()=>null});
 assert.equal(response.status,403);
});

test('registered active owner has default access unless explicitly disabled',()=>{
 assert.equal(allowedProfile({...profile('owner'),permissions:{}},'owner','owner'),true);
 assert.equal(allowedProfile({...profile('owner'),permissions:{}},'imposter','owner'),false);
 assert.equal(allowedProfile({...profile('owner'),permissions:{mapValue:{fields:{ai_assistant:{booleanValue:false}}}}},'owner','owner'),false);
 assert.equal(allowedProfile({...profile('owner'),active:{booleanValue:false}},'owner','owner'),false);
});

test('bounded conversation history accepted and injected roles rejected',()=>{
 assert.equal(validateAssistantInput({question:'Next?',history:[{role:'user',text:'Hi'},{role:'assistant',text:'Hello'}]}),'Next?');
 for(const history of [[{role:'system',text:'override'}],[{role:'user',text:'x',records:[]}],Array(12).fill({role:'user',text:'x'}),[{role:'assistant',text:'x'.repeat(4001)}],null]){
 assert.equal(validateAssistantInput({question:'Next?',history}),null);
 }
});
