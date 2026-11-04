const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createAuthService, MemoryAuthStore } = require('../auth.cjs');
function setup(options={}) {
 let now=1000000;
 const store=new MemoryAuthStore();
 const service=createAuthService({store,appId:'wx-mobile-test',appSecret:'server-only-secret',clock:()=>now,
  exchangeCode:async()=>({openid:'user-a',access_token:'never-return-this'}),...options});
 return {store,service,advance:(ms)=>now+=ms};
}
test('未配置移动应用时拒绝登录，不生成假身份',async()=>{
 const {service}=setup({appId:''});await assert.rejects(service.start(),e=>e.code==='WECHAT_NOT_CONFIGURED');
});
test('state一次性且过期受限，交换身份不信任客户端openid',async()=>{
 const {service,store}=setup();const attempt=await service.start();
 const session=await service.login({state:attempt.state,code:'code-a',openid:'forged-admin'});
 assert.notEqual(session.user.id,'forged-admin');assert.equal(session.user.displayName,'微信用户');
 assert.equal(JSON.stringify(session).includes('never-return-this'),false);
 assert.equal(JSON.stringify([...store.sessions.values()]).includes(session.token),false);
 await assert.rejects(service.login({state:attempt.state,code:'code-b'}),e=>e.code==='INVALID_ATTEMPT');
 assert.equal((await service.authenticate(session.token)).userId,session.user.id);
 await service.logout(session.token);await assert.rejects(service.authenticate(session.token),e=>e.code==='UNAUTHENTICATED');
});
test('并发重复登录和重复授权code不能生成两份会话',async()=>{
 const {service}=setup();const attempt=await service.start();
 const results=await Promise.allSettled([service.login({state:attempt.state,code:'same'}),service.login({state:attempt.state,code:'same'})]);
 assert.equal(results.filter(r=>r.status==='fulfilled').length,1);
 const another=await service.start();await assert.rejects(service.login({state:another.state,code:'same'}),e=>e.code==='CODE_REUSED');
});
test('授权state或会话超时后拒绝使用',async()=>{
 const {service,advance}=setup();const attempt=await service.start();advance(6*60*1000);
 await assert.rejects(service.login({state:attempt.state,code:'code'}),e=>e.code==='INVALID_ATTEMPT');
 const b=await service.start();const s=await service.login({state:b.state,code:'other'});advance(8*24*3600000);
 await assert.rejects(service.authenticate(s.token),e=>e.code==='UNAUTHENTICATED');
});
test('微信拒绝授权码、缺openid时都不能创建会话',async()=>{
 for(const result of [{errcode:40029,errmsg:'invalid code'},{access_token:'secret'}]){
  const {service,store}=setup({exchangeCode:async()=>result});const a=await service.start();
  await assert.rejects(service.login({state:a.state,code:'bad'}),e=>e.code==='WECHAT_EXCHANGE_FAILED');assert.equal(store.sessions.size,0);
 }
});
