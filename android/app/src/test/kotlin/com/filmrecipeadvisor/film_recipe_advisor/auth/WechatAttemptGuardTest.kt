package com.filmrecipeadvisor.film_recipe_advisor.auth
import org.junit.Assert.*
import org.junit.Test

class WechatAttemptGuardTest {
 @Test fun callbackMustMatchAndBeConsumedOnce(){
  val g=WechatAttemptGuard();val state="a".repeat(64)
  assertTrue(g.begin(state,1000));assertFalse(g.begin("b".repeat(64),1001));
  assertTrue(g.consume(state,1002));assertFalse(g.consume(state,1003))
 }
 @Test fun wrongOrExpiredCallbackNeverCompletesLogin(){
  val g=WechatAttemptGuard();val state="a".repeat(64)
  assertTrue(g.begin(state,1000));assertFalse(g.consume("b".repeat(64),1001))
  assertTrue(g.begin(state,1000));assertFalse(g.consume(state,302000))
 }
 @Test fun malformedStateCannotStartAnAttempt(){assertFalse(WechatAttemptGuard().begin("",0))}
}
