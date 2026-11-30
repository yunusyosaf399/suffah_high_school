import {test} from 'node:test';
import assert from 'node:assert/strict';
import {validateRequest,validateOutput} from '../src/index.js';
const input={yearId:'y',classId:'c',subjectId:'s',language:'source',term:'First Term',pages:[{page:4,text:'Addition and subtraction'},{page:5,text:'Number lines'}]};
test('request validates bounded source chunks',()=>{
 assert.deepEqual(validateRequest(input),input);
 assert.throws(()=>validateRequest({...input,pages:[{page:4,text:'a'.repeat(14001)}]}));
 assert.throws(()=>validateRequest({...input,classId:'a/b'}));
});
test('output only contains accepted syllabus fields, not AI dates or IDs',()=>{
 const raw={topics:[{chapter:'Numbers',topic:'Addition',periods:3,objective:'Add numbers',pageStart:4,pageEnd:5,due:'invented',id:'bad'}]};
 assert.deepEqual(validateOutput(raw,input.pages,input.term),[{chapter:'Numbers',topic:'Addition',periods:3,objective:'Add numbers',pages:'PDF 4–5',term:'First Term',due:''}]);
 assert.throws(()=>validateOutput({topics:[{...raw.topics[0],pageEnd:9}]},input.pages,''));
 assert.throws(()=>validateOutput({topics:[{...raw.topics[0],periods:0}]},input.pages,''));
});
test('empty relevant output is valid',()=>assert.deepEqual(validateOutput({topics:[]},input.pages,''),[]));

test('extra page metadata never reaches the model',()=>{
 const clean=validateRequest({...input,pages:[{page:4,text:'Book text',privateData:'discard'}]});
 assert.deepEqual(clean.pages,[{page:4,text:'Book text'}]);
});
