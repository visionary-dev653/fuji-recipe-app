package com.filmrecipeadvisor.film_recipe_advisor.wxapi

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import com.filmrecipeadvisor.film_recipe_advisor.auth.WechatAuthPlugin
import com.tencent.mm.opensdk.modelbase.BaseReq
import com.tencent.mm.opensdk.modelbase.BaseResp
import com.tencent.mm.opensdk.modelmsg.SendAuth
import com.tencent.mm.opensdk.openapi.IWXAPIEventHandler
import com.tencent.mm.opensdk.openapi.WXAPIFactory

class WXEntryActivity:Activity(),IWXAPIEventHandler {
 override fun onCreate(savedInstanceState:Bundle?){super.onCreate(savedInstanceState);handle(intent)}
 override fun onNewIntent(intent:Intent){super.onNewIntent(intent);setIntent(intent);handle(intent)}
 private fun handle(input:Intent?){
  val appId=getSharedPreferences("wechat_public",MODE_PRIVATE).getString("appId",null)
  if(appId==null||input==null){finish();return}
  val api=WXAPIFactory.createWXAPI(this,appId,true)
  try{if(!api.handleIntent(input,this))finish()}catch(_:Exception){finish()}finally{api.detach()}
 }
 override fun onReq(request:BaseReq?){finish()}
 override fun onResp(response:BaseResp?){if(response is SendAuth.Resp)WechatAuthPlugin.current?.onResponse(response);finish()}
}
