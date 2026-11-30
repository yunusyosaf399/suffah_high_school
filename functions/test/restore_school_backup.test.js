const {test}=require('node:test');
const assert=require('node:assert/strict');
const {validPath,decodeValue,prepareBackup}=require('../restore_school_backup');
const db={doc:path=>({path})};
test('typed values decode without changing types',()=>{
  assert.equal(decodeValue({integerValue:'123'},db),123);
  assert.equal(decodeValue({booleanValue:false},db),false);
  assert.deepEqual(decodeValue({arrayValue:[{stringValue:'x'},{nullValue:null}]},db),['x',null]);
  assert.equal(decodeValue({bytesValue:'YWJj'},db).toString(),'abc');
  assert.throws(()=>decodeValue({integerValue:'999999999999999999999'},db));
});
test('validates known paths, duplicate IDs and count',()=>{
  assert.equal(validPath('syllabus_classes/c/years/y/plans/p'),true);
  assert.equal(validPath('unknown/a'),false);
  const d={path:'academic_years/y',fields:{title:{stringValue:'2026–2027'}}};
  assert.deepEqual(prepareBackup({schemaVersion:1,documentCount:1,documents:[d]},db),[{path:d.path,data:{title:'2026–2027'}}]);
  assert.throws(()=>prepareBackup({schemaVersion:1,documentCount:2,documents:[d,d]},db));
});
