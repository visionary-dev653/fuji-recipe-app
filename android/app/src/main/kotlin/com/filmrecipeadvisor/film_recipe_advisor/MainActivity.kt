package com.filmrecipeadvisor.film_recipe_advisor

import com.filmrecipeadvisor.film_recipe_advisor.auth.WechatAuthPlugin
import com.filmrecipeadvisor.film_recipe_advisor.usb.FujiUsbPlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {

    private var wechatAuth: WechatAuthPlugin? = null
    private var fujiUsb: FujiUsbPlugin? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        wechatAuth=WechatAuthPlugin(this,flutterEngine.dartExecutor.binaryMessenger).also { it.attach() }
        // 在此注册（而不是走 GeneratedPluginRegistrant）—— 本插件在 app 模块内，
        // 拿 Activity 上下文最直接，USB 权限对话框必须由 Activity 发起。
        fujiUsb = FujiUsbPlugin(this, flutterEngine.dartExecutor.binaryMessenger).also { it.attach() }
    }

    override fun onDestroy() {
        wechatAuth?.detach()
        wechatAuth=null
        fujiUsb?.detach()
        fujiUsb = null
        super.onDestroy()
    }
}
