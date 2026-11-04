package com.filmrecipeadvisor.film_recipe_advisor.auth

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** 只保存本应用会话密文；密钥位于 Android Keystore，不导出。 */
class EncryptedSessionVault(private val context:Context){
 private val preferences=context.getSharedPreferences("community_auth",Context.MODE_PRIVATE)
 private val alias="${context.packageName}.community.auth.aes"
 private fun key():SecretKey {
  val store=KeyStore.getInstance("AndroidKeyStore").apply{load(null)}
  val existing=store.getKey(alias,null) as? SecretKey
  if(existing!=null)return existing
  return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore").apply{
   init(KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
    .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
    .setRandomizedEncryptionRequired(true).build())
  }.generateKey()
 }
 fun write(data:String){
  require(data.toByteArray(Charsets.UTF_8).size<=8192)
  val cipher=Cipher.getInstance("AES/GCM/NoPadding");cipher.init(Cipher.ENCRYPT_MODE,key())
  val encrypted=cipher.doFinal(data.toByteArray(Charsets.UTF_8))
  val payload="${Base64.encodeToString(cipher.iv,Base64.NO_WRAP)}:${Base64.encodeToString(encrypted,Base64.NO_WRAP)}"
  check(preferences.edit().putString("session",payload).commit())
 }
 fun read():String?{
  val payload=preferences.getString("session",null)?:return null
  val parts=payload.split(":");require(parts.size==2)
  val cipher=Cipher.getInstance("AES/GCM/NoPadding")
  cipher.init(Cipher.DECRYPT_MODE,key(),GCMParameterSpec(128,Base64.decode(parts[0],Base64.NO_WRAP)))
  return String(cipher.doFinal(Base64.decode(parts[1],Base64.NO_WRAP)),Charsets.UTF_8)
 }
 fun clear(){check(preferences.edit().remove("session").commit())}
}
