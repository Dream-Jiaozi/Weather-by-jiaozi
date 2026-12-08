package com.dreamjiaozi.weather
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal object KeyVault {
    private const val alias="qingyu.weathercn.api"
    private const val pref="weathercn_secret_enc"
    private fun key(create:Boolean):SecretKey? {
        val store=KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias,null) as? SecretKey)?.let { return it }
        if(!create) return null
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256).build())
        }.generateKey()
    }
    fun read(prefs:SharedPreferences):String = runCatching {
        val value=prefs.getString(pref,null) ?: return ""
        val data=Base64.decode(value,Base64.NO_WRAP)
        require(data.size>12)
        val cipher=Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE,key(false) ?: return "",GCMParameterSpec(128,data,0,12))
        String(cipher.doFinal(data,12,data.size-12),Charsets.UTF_8)
    }.getOrDefault("")
    fun write(prefs:SharedPreferences,value:String):Boolean = runCatching {
        if(value.isBlank()) { prefs.edit().remove(pref).apply(); return true }
        val cipher=Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE,key(true))
        require(cipher.iv.size==12)
        val encoded=Base64.encodeToString(cipher.iv+cipher.doFinal(value.toByteArray(Charsets.UTF_8)),Base64.NO_WRAP)
        prefs.edit().putString(pref,encoded).apply()
        true
    }.getOrDefault(false)
}
