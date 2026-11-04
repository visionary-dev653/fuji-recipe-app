const {test}=require('node:test');const assert=require('node:assert/strict');
const {CloudbaseAuthStore}=require('../cloudbase-store.cjs');
function fakeDb(result){const doc={get:async()=>result,set:async()=>result,remove:async()=>result};const db={collection:()=>({doc:()=>doc}),runTransaction:async f=>f(db)};return db;}
test('CloudBase返回错误码时不能把存储失败当成会话已保存',async()=>{
 const store=new CloudbaseAuthStore(fakeDb({code:'ACCESS_DENIED',message:'provider-details'}));
 await assert.rejects(store.putSession('id',{}));await assert.rejects(store.getSession('id'));
});
test('读取正常文档并检查state过期',async()=>{
 const store=new CloudbaseAuthStore(fakeDb({data:[{userId:'u',expiresAt:10}]}));
 assert.equal((await store.getSession('id')).userId,'u');assert.equal(await store.takeAttempt('id',11),null);
});
test('新授权不存在的文档按未命中处理，不误判数据库权限异常',async()=>{
 const store=new CloudbaseAuthStore(fakeDb({code:'DATABASE_DOCUMENT_NOT_EXIST'}));
 assert.equal(await store.getSession('missing'),null);
});
