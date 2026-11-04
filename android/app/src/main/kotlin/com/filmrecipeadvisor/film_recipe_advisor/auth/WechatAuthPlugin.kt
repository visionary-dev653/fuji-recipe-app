package com.filmrecipeadvisor.film_recipe_advisor.auth

import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import com.tencent.mm.opensdk.modelbase.BaseResp
import com.tencent.mm.opensdk.modelmsg.SendAuth
import com.tencent.mm.opensdk.openapi.WXAPIFactory
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class WechatAuthPlugin(private val activity:Activity,messenger:BinaryMessenger){
 companion object {@Volatile var current:WechatAuthPlugin?=null;private set}
 private val channel=MethodChannel(messenger,"film_recipe_advisor/wechat_auth")
 private val vault=EncryptedSessionVault(activity.applicationContext)
 private val guard=WechatAttemptGuard()
 private var pending:MethodChannel.Result?=null
 private val handler=Handler(Looper.getMainLooper())
 private val timeout=Runnable{finishError("TIMEOUT")}
 fun attach(){
  current=this
  channel.setMethodCallHandler{call,result->
   try{when(call.method){
    "authorize"->{
     val appId=call.argument<String>("appId")?:"";val state=call.argument<String>("state")?:""
     if(!Regex("^wx[a-zA-Z0-9]{16}$").matches(appId)){result.error("NOT_CONFIGURED",null,null);return@setMethodCallHandler}
     if(pending!=null){result.error("BUSY",null,null);return@setMethodCallHandler}
     val api=WXAPIFactory.createWXAPI(activity,appId,true)
     try{
      if(!api.isWXAppInstalled){result.error("NOT_INSTALLED",null,null);return@setMethodCallHandler}
      if(!api.registerApp(appId)){result.error("NOT_CONFIGURED",null,null);return@setMethodCallHandler}
      if(!guard.begin(state,SystemClock.elapsedRealtime())){result.error("INVALID_STATE",null,null);return@setMethodCallHandler}
      // AppID 是公开标识，用于进程重建后的 SDK 回调解析；不存授权 code 或微信令牌。
      activity.getSharedPreferences("wechat_public",Activity.MODE_PRIVATE).edit().putString("appId",appId).apply()
      pending=result
      val request=SendAuth.Req().apply{scope="snsapi_userinfo";this.state=state}
      if(!api.sendReq(request)){finishError("WECHAT_EXCHANGE_FAILED")}else handler.postDelayed(timeout,300000)
     }finally{api.detach()}
    }
    "writeSession"->{vault.write(call.argument<String>("data")?:throw IllegalArgumentException());result.success(null)}
    "readSession"->{
     try{result.success(vault.read())}catch(_:Exception){vault.clear();result.success(null)}
    }
    "clearSession"->{vault.clear();result.success(null)}
    else->result.notImplemented()
   }}catch(_:Exception){
    if(call.method=="authorize"){if(pending!=null)finishError("WECHAT_EXCHANGE_FAILED") else result.error("WECHAT_EXCHANGE_FAILED",null,null)}
    else result.error("SECURE_STORAGE_FAILED",null,null)
   }
  }
 }
 fun onResponse(response:SendAuth.Resp){
  when(response.errCode){
   BaseResp.ErrCode.ERR_USER_CANCEL->finishError("CANCELLED")
   BaseResp.ErrCode.ERR_AUTH_DENIED->finishError("DENIED")
   BaseResp.ErrCode.ERR_OK->{
    if(!guard.consume(response.state?:"",SystemClock.elapsedRealtime())||response.code.isNullOrEmpty()){finishError("INVALID_STATE");return}
    val result=pending;pending=null;handler.removeCallbacks(timeout)
    result?.success(mapOf("code" to response.code,"state" to response.state))
   }
   else->finishError("WECHAT_EXCHANGE_FAILED")
  }
 }
 private fun finishError(code:String){val result=pending;pending=null;guard.clear();handler.removeCallbacks(timeout);result?.error(code,null,null)}
 fun detach(){finishError("CANCELLED");channel.setMethodCallHandler(null);if(current===this)current=null}
}
