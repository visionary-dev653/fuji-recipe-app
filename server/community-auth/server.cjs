'use strict';
const http=require('node:http');
function createHandler(auth){
 // 网关仍须配置分布式限流；本地上限用于防止单实例无限增长。
 const requests=new Map();
 return async(req,res)=>{
  const send=(status,data)=>{res.writeHead(status,{'content-type':'application/json; charset=utf-8','cache-control':'no-store'});res.end(JSON.stringify(data));};
  try{
   const path=new URL(req.url,'http://localhost').pathname;
   const token=/^Bearer ([A-Za-z0-9_-]+)$/.exec(req.headers.authorization??'')?.[1];
   if(req.method==='GET'&&path==='/health')return send(200,{configured:auth.configured()});
   if(req.method==='GET'&&path==='/auth/me'){const s=await auth.authenticate(token);return send(200,{user:{id:s.userId,displayName:'微信用户'},expiresAt:s.expiresAt});}
   if(req.method!=='POST')return send(404,{error:{code:'NOT_FOUND'}});
   if(req.headers['content-type']?.split(';')[0]!=='application/json')return send(415,{error:{code:'JSON_REQUIRED'}});
   const ip=req.socket.remoteAddress;const now=Date.now();const bucket=requests.get(ip);
   if(bucket&&now-bucket.time<60000&&bucket.count>=20)return send(429,{error:{code:'RATE_LIMITED'}});
   if(!bucket||now-bucket.time>=60000){if(requests.size>=10000)requests.clear();requests.set(ip,{time:now,count:1});}else bucket.count++;
   let body='';for await(const chunk of req){body+=chunk;if(Buffer.byteLength(body)>16384)return send(413,{error:{code:'BODY_TOO_LARGE'}});}
   let input;try{input=JSON.parse(body||'{}');}catch{return send(400,{error:{code:'INVALID_JSON'}});}
   if(!input||typeof input!=='object'||Array.isArray(input))return send(400,{error:{code:'INVALID_REQUEST'}});
   if(path==='/auth/wechat/start')return send(200,await auth.start());
   if(path==='/auth/wechat/login')return send(200,await auth.login(input));
   if(path==='/auth/logout')return send(200,await auth.logout(token));
   return send(404,{error:{code:'NOT_FOUND'}});
  }catch(e){const known=typeof e.code==='string'&&['WECHAT_NOT_CONFIGURED','INVALID_REQUEST','INVALID_ATTEMPT','CODE_REUSED','WECHAT_EXCHANGE_FAILED','UNAUTHENTICATED'].includes(e.code);send(known?e.status:500,{error:{code:known?e.code:'INTERNAL_ERROR'}});}
 };
}
if(require.main===module){
 const module=require('@cloudbase/js-sdk');const cloudbase=module.default??module;
 const {CloudbaseAuthStore}=require('./cloudbase-store.cjs');
 const {createAuthService,exchangeWechatCode}=require('./auth.cjs');
 const env=process.env.CLOUDBASE_ENV_ID,accessKey=process.env.CLOUDBASE_APIKEY;
 if(!env||!accessKey)throw new Error('CloudBase HTTP 函数需要服务端环境凭据');
 const app=cloudbase.init({env,accessKey});
 const auth=createAuthService({store:new CloudbaseAuthStore(app.database()),appId:process.env.WECHAT_MOBILE_APP_ID,appSecret:process.env.WECHAT_MOBILE_APP_SECRET,exchangeCode:exchangeWechatCode});
 http.createServer(createHandler(auth)).listen(9000,'0.0.0.0');
}
module.exports={createHandler};
