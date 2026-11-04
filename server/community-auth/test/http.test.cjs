const {test}=require('node:test');const assert=require('node:assert/strict');const http=require('node:http');
const {createHandler}=require('../server.cjs');const {createAuthService,MemoryAuthStore}=require('../auth.cjs');
async function setup(t,configured=true){
 const auth=createAuthService({store:new MemoryAuthStore(),appId:configured?'wx-mobile-test':'',appSecret:'server-only',exchangeCode:async()=>({openid:'real-user',access_token:'wechat-secret'})});
 const server=http.createServer(createHandler(auth));await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));t.after(()=>new Promise(resolve=>server.close(resolve)));
 const base=`http://127.0.0.1:${server.address().port}`;
 return {call:async(path,body,token)=>fetch(base+path,{method:body===undefined?'GET':'POST',headers:{'Content-Type':'application/json',...(token?{Authorization:`Bearer ${token}`}:{})},...(body===undefined?{}:{body:JSON.stringify(body)})}),auth};
}
test('实际HTTP服务启动、登录、读取本人和注销链路',async t=>{
 const {call}=await setup(t);const a=await (await call('/auth/wechat/start',{})).json();
 const response=await call('/auth/wechat/login',{state:a.state,code:'code',openid:'attacker'});assert.equal(response.status,200);assert.equal(response.headers.get('cache-control'),'no-store');
 const session=await response.json();assert.equal(JSON.stringify(session).includes('wechat-secret'),false);
 const me=await (await call('/auth/me',undefined,session.token)).json();assert.equal(me.user.id,session.user.id);assert.equal(me.token,undefined);
 assert.equal((await call('/auth/me')).status,401);assert.equal((await call('/auth/logout',{},session.token)).status,200);assert.equal((await call('/auth/me',undefined,session.token)).status,401);
});
test('未配置和无效请求不会返回内部异常或密钥',async t=>{
 const {call}=await setup(t,false);const response=await call('/auth/wechat/start',{});assert.equal(response.status,503);assert.deepEqual(await response.json(),{error:{code:'WECHAT_NOT_CONFIGURED'}});
 assert.equal((await call('/auth/wechat/login',null)).status,400);assert.equal((await call('/unknown',{})).status,404);
});
test('实际服务拒绝过大请求',async t=>{
 const {call}=await setup(t);assert.equal((await call('/auth/wechat/login',{code:'a'.repeat(17000)})).status,413);
});
