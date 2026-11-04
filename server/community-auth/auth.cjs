'use strict';
const {randomBytes,createHash}=require('node:crypto');
const digest=value=>createHash('sha256').update(value).digest('hex');
const error=(code,status=400)=>Object.assign(new Error(code),{code,status});
const STATE_TTL=5*60*1000,SESSION_TTL=7*24*3600000;
function createAuthService({store,appId,appSecret,exchangeCode,clock=Date.now}){
 const configured=()=>Boolean(appId&&appSecret);
 return {
  configured,
  async start(){
   if(!configured())throw error('WECHAT_NOT_CONFIGURED',503);
   const state=randomBytes(32).toString('hex');
   await store.putAttempt(digest(state),{expiresAt:clock()+STATE_TTL});
   return {appId,state,expiresAt:clock()+STATE_TTL};
  },
  async login(input){
   if(!configured())throw error('WECHAT_NOT_CONFIGURED',503);
   if(typeof input.state!=='string'||!/^[a-f0-9]{64}$/.test(input.state)||typeof input.code!=='string'||input.code.length<1||input.code.length>256)throw error('INVALID_REQUEST');
   if(!await store.takeAttempt(digest(input.state),clock()))throw error('INVALID_ATTEMPT');
   if(!await store.claimCode(digest(`${appId}:${input.code}`),clock()+STATE_TTL))throw error('CODE_REUSED');
   let identity;
   try{identity=await exchangeCode({appId,appSecret,code:input.code});}catch{throw error('WECHAT_EXCHANGE_FAILED',502);}
   if(identity?.errcode||typeof identity?.openid!=='string'||!identity.openid||identity.openid.length>256)throw error('WECHAT_EXCHANGE_FAILED',502);
   const userId=digest(`${appId}:${identity.openid}`);
   const token=randomBytes(32).toString('base64url');const expiresAt=clock()+SESSION_TTL;
   await store.putSession(digest(token),{userId,expiresAt});
   // 微信 access_token、openid 和 AppSecret 均不返回移动端、不写日志。
   return {token,expiresAt,user:{id:userId,displayName:'微信用户'}};
  },
  async authenticate(token){
   if(typeof token!=='string'||!/^[A-Za-z0-9_-]{43}$/.test(token))throw error('UNAUTHENTICATED',401);
   const session=await store.getSession(digest(token));
   if(!session||session.expiresAt<=clock())throw error('UNAUTHENTICATED',401);
   return session;
  },
  async logout(token){await this.authenticate(token);await store.deleteSession(digest(token));return {ok:true};},
 };
}
class MemoryAuthStore {
 constructor(){this.attempts=new Map();this.codes=new Map();this.sessions=new Map();}
 async putAttempt(id,record){this.attempts.set(id,record);}
 async takeAttempt(id,now){const r=this.attempts.get(id);this.attempts.delete(id);return r&&r.expiresAt>now?r:null;}
 async claimCode(id,expiresAt){if(this.codes.has(id))return false;this.codes.set(id,{expiresAt});return true;}
 async putSession(id,record){this.sessions.set(id,record);}
 async getSession(id){return this.sessions.get(id);}
 async deleteSession(id){this.sessions.delete(id);}
}
async function exchangeWechatCode({appId,appSecret,code}){
 const url=new URL('https://api.weixin.qq.com/sns/oauth2/access_token');
 url.search=new URLSearchParams({appid:appId,secret:appSecret,code,grant_type:'authorization_code'}).toString();
 const response=await fetch(url,{signal:AbortSignal.timeout(10000),redirect:'error'});
 if(!response.ok)throw error('WECHAT_EXCHANGE_FAILED',502);
 return response.json();
}
module.exports={createAuthService,MemoryAuthStore,exchangeWechatCode};
