package vn.hu_tiet_kiem

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import java.io.File
import java.io.FileNotFoundException
import java.security.GeneralSecurityException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal class SessionVault(context: Context) {
    private val file = AtomicFile(File(context.noBackupFilesDir, "account-session"))
    private val keys = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    fun read(): String? {
        val contents = try {
            file.readFully()
        } catch (_: FileNotFoundException) {
            return null
        }
        return try {
            if (contents.size < 29 || contents[0] != 1.toByte()) {
                throw GeneralSecurityException("Invalid session data")
            }
            val key = keys.getKey(ALIAS, null) as? SecretKey
                ?: throw GeneralSecurityException("Missing session key")
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, contents, 1, 12))
            String(cipher.doFinal(contents, 13, contents.size - 13), Charsets.UTF_8)
        } catch (_: GeneralSecurityException) {
            clear()
            null
        }
    }

    fun save(value: String) {
        val key = (keys.getKey(ALIAS, null) as? SecretKey) ?: KeyGenerator
            .getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply {
                init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .build())
            }.generateKey()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key)
        val contents = byteArrayOf(1) + cipher.iv + cipher.doFinal(value.toByteArray(Charsets.UTF_8))
        val stream = file.startWrite()
        try {
            stream.write(contents)
            file.finishWrite(stream)
        } catch (error: Exception) {
            file.failWrite(stream)
            throw error
        }
    }

    fun clear() {
        // Removing the key invalidates the ciphertext even if the file cannot be removed.
        keys.deleteEntry(ALIAS)
        file.delete()
    }

    companion object {
        private const val ALIAS = "hu-tiet-kiem-session-v1"
    }
}
