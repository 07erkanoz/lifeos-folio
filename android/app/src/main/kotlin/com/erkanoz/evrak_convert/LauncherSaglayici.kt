package com.erkanoz.evrak_convert

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.Build
import org.json.JSONObject
import java.io.File
import java.util.Calendar

/**
 * LifeOS Launcher'ın brifingi için salt okunur veri kapısı (yetki: `<uygulama>.launcher`).
 * Yalnız launcher'a cevap verir: her çağrıda çağıranın paketi VE imza sertifikası
 * (SHA-256) denetlenir. Hat'ın kapısından (HatSaglayici) ayrıdır.
 *
 *   durum → ACIK, GUNCELLEME_MS
 *   ozet  → TUR, ZAMAN_MS, SAATLI, BASLIK, ALT, TUTAR, GECIKTI
 *
 * Özeti Dart tarafı yazar (lib/services/launcher/launcher_bridge.dart), yalnız ayar
 * açıkken; kapanınca dosya silinir ve ACIK 0 döner.
 */
class LauncherSaglayici : ContentProvider() {
    companion object {
        const val LAUNCHER = "com.erkan.lifeos.launcher"
        private val IMZA = "72b2d4275a7cf7f4e48079bc8d3e2b2335c11b6bb19f737d10d32a4c049aa134"
            .chunked(2).map { it.toInt(16).toByte() }.toByteArray()
        private val DURUM = arrayOf("ACIK", "GUNCELLEME_MS")
        private val OZET = arrayOf("TUR", "ZAMAN_MS", "SAATLI", "BASLIK", "ALT", "TUTAR", "GECIKTI")

        /** Launcher yüklü ve imzası bizim yayın imzamız mı (ayar yalnız o zaman görünür). */
        fun kurulu(c: Context): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && try {
            c.packageManager.hasSigningCertificate(LAUNCHER, IMZA, PackageManager.CERT_INPUT_SHA256)
        } catch (_: Exception) {
            false
        }

        fun dosya(c: Context) = File(c.filesDir, "launcher/ozet.json")
    }

    override fun onCreate(): Boolean = true

    private fun ctx(): Context = context ?: throw IllegalStateException("bağlam yok")

    private fun launcherMi() {
        if (callingPackage != LAUNCHER) throw SecurityException("Yalnız LifeOS Launcher erişebilir")
        if (!kurulu(ctx())) throw SecurityException("LifeOS Launcher imzası eşleşmiyor")
    }

    private fun ozet(): JSONObject? = try {
        JSONObject(dosya(ctx()).readText())
    } catch (_: Exception) {
        null
    }

    override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor {
        launcherMi()
        val j = ozet()
        val acik = j != null
        if (uri.pathSegments.firstOrNull() == "durum") {
            return MatrixCursor(DURUM).apply { addRow(arrayOf<Any?>(if (acik) 1 else 0, if (acik) j?.optLong("GUNCELLEME_MS") ?: 0L else 0L)) }
        }
        val imlec = MatrixCursor(OZET)
        if (!acik || uri.pathSegments.firstOrNull() != "ozet") return imlec
        val bugun = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        val l = j?.optJSONArray("satirlar") ?: return imlec
        for (i in 0 until l.length()) {
            val o = l.optJSONObject(i) ?: continue
            val zaman = o.optLong("ZAMAN_MS")
            // Gecikme burada hesaplanır: özet dünden kalmış olsa da doğru çıkar. Geçmiş duruşma gecikmiş iş değildir.
            val gecti = zaman < bugun
            if (gecti && o.optString("TUR") == "durusma") continue
            imlec.addRow(arrayOf<Any?>(o.optString("TUR"), zaman, o.optInt("SAATLI"), o.optString("BASLIK"), o.optString("ALT"), o.optString("TUTAR"), if (gecti) 1 else 0))
        }
        return imlec
    }

    // Salt okunur.
    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int = 0
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0
}
