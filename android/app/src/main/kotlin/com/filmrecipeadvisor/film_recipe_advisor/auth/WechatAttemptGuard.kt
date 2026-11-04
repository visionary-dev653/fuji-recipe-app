package com.filmrecipeadvisor.film_recipe_advisor.auth

/** 单次授权状态，只在收到匹配且未过期的回调时通过。 */
class WechatAttemptGuard {
 private var pending:String?=null
 private var started:Long=0
 @Synchronized fun begin(state:String,now:Long):Boolean {
  if(pending!=null || !Regex("^[a-f0-9]{64}$").matches(state))return false
  pending=state;started=now;return true
 }
 @Synchronized fun consume(state:String,now:Long):Boolean {
  val expected=pending;pending=null
  return expected!=null && expected==state && now>=started && now-started<=300000
 }
 @Synchronized fun clear(){pending=null}
}
