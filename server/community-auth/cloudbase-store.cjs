'use strict';
// CloudBase 事务负责原子消费 state 与防止授权码重复使用。
const ATTEMPTS='community_auth_attempts',CODES='community_auth_codes',SESSIONS='community_auth_sessions';
function checked(result){if(result?.code && result.code!=='0'){throw Object.assign(new Error('CloudBase storage operation failed'),{code:'STORAGE_ERROR'});}return result;}
async function read(doc){
 try{const response=await doc.get();if(['DATABASE_DOCUMENT_NOT_EXIST','DOCUMENT_NOT_FOUND'].includes(response?.code))return null;const r=checked(response);return Array.isArray(r.data)?r.data[0]??null:r.data??null;}
 catch(e){if(['DATABASE_DOCUMENT_NOT_EXIST','DOCUMENT_NOT_FOUND'].includes(e.code))return null;throw e;}
}
class CloudbaseAuthStore {
 constructor(db){this.db=db;}
 async putAttempt(id,record){checked(await this.db.collection(ATTEMPTS).doc(id).set(record));}
 async takeAttempt(id,now){return this.db.runTransaction(async transaction=>{
  const doc=transaction.collection(ATTEMPTS).doc(id);const r=await read(doc);if(!r)return null;
  checked(await doc.remove());return r.expiresAt>now?r:null;
 });}
 async claimCode(id,expiresAt){return this.db.runTransaction(async transaction=>{
  const doc=transaction.collection(CODES).doc(id);if(await read(doc))return false;checked(await doc.set({expiresAt}));return true;
 });}
 async putSession(id,record){checked(await this.db.collection(SESSIONS).doc(id).set(record));}
 async getSession(id){return read(this.db.collection(SESSIONS).doc(id));}
 async deleteSession(id){checked(await this.db.collection(SESSIONS).doc(id).remove());}
}
module.exports={CloudbaseAuthStore};
