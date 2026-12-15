package com.erkanoz.evrak_convert

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Hat (com.erkan.hat.telefon) için veri kapısı (docs/HAT-ENTEGRASYONU.md).
 * Yalnız Hat'a cevap verir: her çağrıda çağıranın paketi VE imza sertifikası
 * (SHA-256) denetlenir.
 *
 * Folio, Hat'ın görebileceğini `files/hat/ozet.json`'a yazar (Dart:
 * lib/services/hat/hat_bridge.dart); bu kapı onu okur, Folio açık olsun
 * olmasın. Gizli notlar, Hat'ta gizli müvekkiller ve izin yoksa para
 * özete hiç girmez. Hat'ın görüşme notları `files/hat/gelen/<id>.json`'da
 * bekler; Folio açılınca görüşme tutanağı olarak kaydeder.
 *
 *   query  muvekkil?numara=a,b,…           numaradan müvekkil (toplu)
 *   query  muvekkil/eslesmemis              numarası olmayan müvekkiller (Hat rehberle eşleştirir)
 *   insert numara (MID, NUMARA)             eşleştirilen numara: hemen geçerli, Folio karta yazar
 *   query  muvekkil/eslesmis                numarası olan müvekkiller (MID, AD, NUMARA, BEKLIYOR)
 *   delete numara?mid=…&numara=…            eşleşmeyi ayır: hemen düşer, Folio karttan siler
 *   query  muvekkil/<MID>/dosyalar|takvim|isler|hesap|notlar   (takvim?gun=60)
 *   query  durum                             teşhis: ayarlar, özetin yaşı ve sayısı
 *   insert gorusme ; update/delete gorusme/<id>
 */
class HatSaglayici : ContentProvider() {
    companion object {
        const val HAT = "com.erkan.hat.telefon"
        private val HAT_IMZA = "EF64844C295B072B26CA9D2A49702ACB7F327CD3712C1030B9BA77080C053B12"
            .chunked(2).map { it.toInt(16).toByte() }.toByteArray()

        val MUVEKKIL = arrayOf("NUMARA", "MID", "AD", "KURUM", "DOSYA", "ACIK", "ISTINAF", "DURDURULMUS", "GUNCELLEME_MS")
        val DOSYALAR = arrayOf(
            "DOSYA_KEY", "NO", "BIRIM", "TUR", "KARSI", "DURUM", "DURUM_YAZI", "DURUSMA_MS", "DURUSMA_ISLEM",
            "SURE_MS", "SURE_TUR", "SON_EVRAK", "SON_EVRAK_MS", "SON_NOT", "SON_NOT_MS",
        )
        val TAKVIM = arrayOf("TUR", "ZAMAN_MS", "DOSYA_KEY", "NO", "BIRIM", "ISLEM", "KARSI", "TUTAR")
        val ISLER = arrayOf("IS_ID", "METIN", "DOSYA_KEY", "NO", "BIRIM", "ASAMA", "ASAMA_YAZI", "ONCELIK", "SON_MS")
        val HESAP = arrayOf(
            "DOSYA_KEY", "NO", "UCRET", "UCRET_KURUS", "ODENEN", "ODENEN_KURUS", "KALAN", "KALAN_KURUS",
            "GECIKEN", "GECIKEN_KURUS", "GECIKEN_ADET", "SIRADAKI_MS", "MASRAF_AVANS", "MASRAF_AVANS_KURUS",
        )
        val NOTLAR = arrayOf("DOSYA_KEY", "NO", "METIN", "ZAMAN_MS", "TELEFON")
        val DURUM = arrayOf("BILGI", "PARA", "NOT", "OZET_ADET", "OZET_MS", "YAZILDI_MS", "ESLESMIS_ADET", "ESLESMEMIS_ADET")
        val ESLESMEMIS = arrayOf("MID", "AD", "KURUM", "DOSYA", "ACIK", "DURUSMA_MS")
        val ESLESMIS = arrayOf("MID", "AD", "NUMARA", "BEKLIYOR")

        /** Görüşme notunun Hat'tan alınan alanları (başkası yazılmaz). */
        private val GORUSME_ALANLARI = setOf(
            "MID", "DOSYA_KEYLER", "NOT", "BASLANGIC_MS", "SURE_SN", "YON", "CEVAPLANDI", "HAT_ID",
            "HATIRLAT", "HATIRLAT_MS", "BITTI",
        )

        /** Hat yüklü ve imzası Hat'ın yayın imzası mı (Folio'da Hat ayarları yalnız o zaman görünür). */
        fun kurulu(c: Context): Boolean {
            val pm = c.packageManager
            return try {
                if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.P) {
                    pm.hasSigningCertificate(HAT, HAT_IMZA, PackageManager.CERT_INPUT_SHA256)
                } else {
                    @Suppress("DEPRECATION")
                    val imzalar = pm.getPackageInfo(HAT, PackageManager.GET_SIGNATURES).signatures ?: emptyArray()
                    val md = java.security.MessageDigest.getInstance("SHA-256")
                    imzalar.any { md.digest(it.toByteArray()).contentEquals(HAT_IMZA) }
                }
            } catch (_: Exception) {
                false
            }
        }

        /** Son 10 hane: 0532…, +90 532…, 532… aynı numara. */
        fun anahtar(numara: String): String = numara.filter { it.isDigit() }.takeLast(10)
    }

    override fun onCreate(): Boolean = true

    private fun ctx(): Context = context ?: throw IllegalStateException("bağlam yok")

    private fun klasor() = File(ctx().filesDir, "hat")
    private fun gelen() = File(klasor(), "gelen")
    private fun numara() = File(klasor(), "numara")

    /** Folio'nun henüz karta işlemediği istekler, sırasıyla: eklenen (MID → anahtarlar) ve ayrılan (MID → anahtarlar). */
    private class Bekleyen(val imza: String, val eklenen: Map<String, Set<String>>, val silinen: Map<String, Set<String>>)

    private fun bekleyenNumaralar(): Bekleyen {
        val d = numara().listFiles { f -> f.name.endsWith(".json") }?.sortedBy { it.name } ?: return Bekleyen("", emptyMap(), emptyMap())
        val ek = HashMap<String, MutableSet<String>>()
        val sil = HashMap<String, MutableSet<String>>()
        for (f in d) {
            val j = try { JSONObject(f.readText()) } catch (_: Exception) { continue }
            val mid = j.optString("MID")
            val a = anahtar(j.optString("NUMARA"))
            if (j.optInt("SIL") == 1) { ek[mid]?.remove(a); sil.getOrPut(mid) { mutableSetOf() }.add(a) }
            else { sil[mid]?.remove(a); ek.getOrPut(mid) { mutableSetOf() }.add(a) }
        }
        return Bekleyen(d.joinToString(",") { it.name + ":" + it.lastModified() }, ek, sil)
    }
    private var bekleyen = Bekleyen("", emptyMap(), emptyMap())

    /** Çağıran gerçekten Hat mı? Değilse hiçbir şey verilmez. */
    private fun hatMi() {
        if (callingPackage != HAT) throw SecurityException("Yalnız Hat erişebilir")
        if (!kurulu(ctx())) throw SecurityException("Hat imzası eşleşmiyor")
    }

    // Özet bir kez çözülür; dosya değişince yeniden okunur.
    private var okunan = -1L
    private var okunanBekleyen = ""
    private var ozet: JSONObject? = null
    /** Numara anahtarı → o numaranın müvekkilleri (bir kişi hem kendisi hem şirketi için müvekkil olabilir). */
    private var numaralar: Map<String, List<JSONObject>> = emptyMap()
    private var kimlikler: Map<String, JSONObject> = emptyMap()

    @Synchronized
    private fun ozet(): JSONObject? {
        val f = File(klasor(), "ozet.json")
        if (!f.exists()) { ozet = null; okunan = -1L; return null }
        val m = f.lastModified()
        val b = bekleyenNumaralar()
        val imza = b.imza
        if (m == okunan && imza == okunanBekleyen && ozet != null) return ozet
        val j = try { JSONObject(f.readText()) } catch (_: Exception) { return ozet }
        val n = HashMap<String, MutableList<JSONObject>>()
        fun ekle(a: String, o: JSONObject) {
            if (a.length != 10) return
            val l = n.getOrPut(a) { mutableListOf() }
            if (l.none { it.optString("MID") == o.optString("MID") }) l += o
        }
        val k = HashMap<String, JSONObject>()
        val liste = j.optJSONArray("muvekkiller") ?: JSONArray()
        for (i in 0 until liste.length()) {
            val o = liste.optJSONObject(i) ?: continue
            val mid = o.optString("MID")
            k[mid] = o
            val silinen = b.silinen[mid].orEmpty()
            val nl = o.optJSONArray("NUMARALAR")
            if (nl != null) for (x in 0 until nl.length()) {
                val a = anahtar(nl.optString(x))
                if (a !in silinen) ekle(a, o)
            }
            for (a in b.eklenen[mid].orEmpty()) ekle(a, o)
        }
        ozet = j; numaralar = n; kimlikler = k; okunan = m; okunanBekleyen = imza; bekleyen = b
        return j
    }

    private fun ayar(ad: String, varsayilan: Boolean): Boolean =
        ozet()?.optJSONObject("ayar")?.optBoolean(ad, varsayilan) ?: varsayilan

    private fun satirlar(imlec: MatrixCursor, sutunlar: Array<String>, dizi: JSONArray?, suz: (JSONObject) -> Boolean = { true }) {
        if (dizi == null) return
        for (i in 0 until dizi.length()) {
            val o = dizi.optJSONObject(i) ?: continue
            if (!suz(o)) continue
            imlec.addRow(sutunlar.map { s -> if (o.has(s) && !o.isNull(s)) o.get(s) else null }.toTypedArray())
        }
    }

    override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor {
        hatMi()
        val s = uri.pathSegments
        if (s.firstOrNull() == "durum") return durum()
        if (s.firstOrNull() != "muvekkil") return MatrixCursor(MUVEKKIL)
        val j = ozet()
        val bilgi = j?.optJSONObject("ayar")?.optBoolean("bilgi", false) ?: false
        if (s.size == 2 && s[1] == "eslesmemis") return eslesmemis(j, bilgi)
        if (s.size == 2 && s[1] == "eslesmis") return eslesmis(j, bilgi)
        if (s.size == 1) {
            val imlec = MatrixCursor(MUVEKKIL)
            if (j == null || !bilgi) return imlec
            val zaman = j.optLong("GUNCELLEME_MS")
            val istenen = (uri.getQueryParameter("numara") ?: "").split(',').map { it.trim() }.filter { it.isNotEmpty() }.take(200)
            for (n in istenen) for (o in numaralar[anahtar(n)].orEmpty()) {
                imlec.addRow(arrayOf<Any?>(
                    n, o.optString("MID"), o.optString("AD"), o.optInt("KURUM"), o.optInt("DOSYA"), o.optInt("ACIK"),
                    o.optInt("ISTINAF"), o.optInt("DURDURULMUS"), zaman,
                ))
            }
            return imlec
        }
        val tur = s.getOrNull(2) ?: ""
        val sutunlar = when (tur) {
            "dosyalar" -> DOSYALAR
            "takvim" -> TAKVIM
            "isler" -> ISLER
            "hesap" -> HESAP
            "notlar" -> NOTLAR
            else -> return MatrixCursor(MUVEKKIL)
        }
        val imlec = MatrixCursor(sutunlar)
        if (j == null || !bilgi) return imlec
        val o = kimlikler[s[1]] ?: return imlec
        when (tur) {
            "takvim" -> {
                val gun = uri.getQueryParameter("gun")?.toIntOrNull()?.coerceIn(1, 400) ?: 60
                val son = System.currentTimeMillis() + gun * 86_400_000L
                satirlar(imlec, sutunlar, o.optJSONArray("takvim")) { it.optLong("ZAMAN_MS") <= son }
            }
            "hesap" -> if (j.optJSONObject("ayar")?.optBoolean("para", false) == true) satirlar(imlec, sutunlar, o.optJSONArray("hesap"))
            else -> satirlar(imlec, sutunlar, o.optJSONArray(tur))
        }
        return imlec
    }

    /** Numarası olan (bekleyen eşleştirmeler dahil) müvekkil kimlikleri. */
    private fun numaraliKimlikler(): Set<String> = numaralar.values.flatten().map { it.optString("MID") }.toSet()

    /** Numarası olmayan müvekkiller: Hat bunları rehberdeki adlarla eşleştirmeyi önerir. */
    private fun eslesmemis(j: JSONObject?, bilgi: Boolean): Cursor {
        val imlec = MatrixCursor(ESLESMEMIS)
        if (j == null || !bilgi) return imlec
        val numarali = numaraliKimlikler()
        val liste = j.optJSONArray("muvekkiller") ?: return imlec
        for (i in 0 until liste.length()) {
            val o = liste.optJSONObject(i) ?: continue
            val mid = o.optString("MID")
            if (mid.isEmpty() || mid in numarali) continue
            var durusma = 0L
            val t = o.optJSONArray("takvim")
            if (t != null) for (x in 0 until t.length()) {
                val r = t.optJSONObject(x) ?: continue
                if (r.optString("TUR") == "durusma") { durusma = r.optLong("ZAMAN_MS"); break }
            }
            imlec.addRow(arrayOf<Any?>(mid, o.optString("AD"), o.optInt("KURUM"), o.optInt("DOSYA"), o.optInt("ACIK"), durusma))
        }
        return imlec
    }

    /** Numarası olan müvekkiller, numara başına bir satır; BEKLIYOR: Folio henüz karta yazmadı. */
    private fun eslesmis(j: JSONObject?, bilgi: Boolean): Cursor {
        val imlec = MatrixCursor(ESLESMIS)
        if (j == null || !bilgi) return imlec
        for ((a, o) in numaralar.entries.flatMap { (a, l) -> l.map { a to it } }.sortedBy { it.second.optString("AD") }) {
            val mid = o.optString("MID")
            imlec.addRow(arrayOf<Any?>(mid, o.optString("AD"), a, if (a in bekleyen.eklenen[mid].orEmpty()) 1 else 0))
        }
        return imlec
    }

    /** Teşhis: Hat müvekkil bulamayınca nedenini yazabilsin (kişisel veri yok). */
    private fun durum(): Cursor {
        val f = File(klasor(), "ozet.json")
        val j = ozet()
        val imlec = MatrixCursor(DURUM)
        imlec.addRow(arrayOf<Any?>(
            if (ayar("bilgi", false)) 1 else 0,
            if (ayar("para", false)) 1 else 0,
            if (ayar("not", true)) 1 else 0,
            if (j == null) -1 else (j.optJSONArray("muvekkiller")?.length() ?: 0),
            j?.optLong("GUNCELLEME_MS") ?: 0L,
            if (f.exists()) f.lastModified() else 0L,
            if (j == null) 0 else numaraliKimlikler().size,
            if (j == null) 0 else (j.optJSONArray("muvekkiller")?.length() ?: 0) - numaraliKimlikler().size,
        ))
        return imlec
    }

    // --- Görüşme notları ---

    private fun yaz(f: File, j: JSONObject) {
        f.parentFile?.mkdirs()
        val gecici = File(f.parentFile, ".${f.name}.yaziliyor")
        gecici.writeText(j.toString())
        if (!gecici.renameTo(f)) { f.writeText(j.toString()); gecici.delete() }
    }

    private fun alanlar(j: JSONObject, v: ContentValues) {
        for (a in v.keySet()) {
            if (a !in GORUSME_ALANLARI) continue
            when (val x = v.get(a)) {
                null -> j.remove(a)
                is Boolean -> j.put(a, if (x) 1 else 0)
                is Number -> j.put(a, x.toLong())
                else -> j.put(a, x.toString().take(if (a == "NOT") 4000 else 500))
            }
        }
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? {
        hatMi()
        if (uri.pathSegments.firstOrNull() == "numara" && values != null) return numaraEkle(uri, values)
        if (uri.pathSegments.firstOrNull() != "gorusme" || values == null) return null
        if (!ayar("not", true)) return null
        val mid = values.getAsString("MID") ?: ""
        val hatId = values.getAsString("HAT_ID") ?: ""
        if (mid.isEmpty() || hatId.isEmpty() || hatId.length > 64) return null
        synchronized(HatSaglayici::class.java) {
            val p = ctx().getSharedPreferences("hat_koprusu", Context.MODE_PRIVATE)
            val id = p.getLong("son_taslak", 0L) + 1
            p.edit().putLong("son_taslak", id).apply()
            val j = JSONObject().put("_id", id).put("_zaman", System.currentTimeMillis())
            alanlar(j, values)
            yaz(File(gelen(), "$id.json"), j)
            return Uri.parse("content://${uri.authority}/gorusme/$id")
        }
    }

    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int {
        hatMi()
        val id = taslakId(uri) ?: return 0
        if (values == null) return 0
        synchronized(HatSaglayici::class.java) {
            val f = File(gelen(), "$id.json")
            if (!f.exists()) return 0
            val j = try { JSONObject(f.readText()) } catch (_: Exception) { return 0 }
            alanlar(j, values)
            yaz(f, j)
        }
        return 1
    }

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int {
        hatMi()
        if (uri.pathSegments.firstOrNull() == "numara") return numaraAyir(uri)
        val id = taslakId(uri) ?: return 0
        synchronized(HatSaglayici::class.java) {
            return if (File(gelen(), "$id.json").delete()) 1 else 0
        }
    }

    /**
     * Hat'ta rehberle eşleştirilen numara: hemen bu müvekkilin numarası sayılır; Folio açılınca (ya da arka plan
     * görevinde) müvekkil kartının telefon alanına yazılır (boşsa telefon, değilse ikinci telefon).
     */
    private fun numaraEkle(uri: Uri, v: ContentValues): Uri? {
        if (!ayar("bilgi", false)) return null
        val mid = v.getAsString("MID") ?: ""
        val no = (v.getAsString("NUMARA") ?: "").filter { it.isDigit() || it == '+' }.take(20)
        if (mid.isEmpty() || mid.length > 300 || anahtar(no).length != 10) return null
        ozet()
        if (!kimlikler.containsKey(mid)) return null
        synchronized(HatSaglayici::class.java) {
            val p = ctx().getSharedPreferences("hat_koprusu", Context.MODE_PRIVATE)
            val id = p.getLong("son_numara", 0L) + 1
            p.edit().putLong("son_numara", id).apply()
            yaz(File(numara(), "%08d.json".format(id)),
                JSONObject().put("MID", mid).put("NUMARA", no).put("_zaman", System.currentTimeMillis()))
            return Uri.parse("content://${uri.authority}/numara/$id")
        }
    }

    /**
     * Yanlış eşleşmeyi ayır: numara hemen o müvekkilin sayılmaz; Folio açılınca kartın telefonundan silinir. Folio'da
     * elle yazılmış bir numara da aynı yolla ayrılır (Hat bunu sorarak yapar).
     */
    private fun numaraAyir(uri: Uri): Int {
        if (!ayar("bilgi", false)) return 0
        val mid = uri.getQueryParameter("mid") ?: ""
        val no = (uri.getQueryParameter("numara") ?: "").filter { it.isDigit() || it == '+' }.take(20)
        if (mid.isEmpty() || anahtar(no).length != 10) return 0
        ozet()
        if (!kimlikler.containsKey(mid)) return 0
        synchronized(HatSaglayici::class.java) {
            val p = ctx().getSharedPreferences("hat_koprusu", Context.MODE_PRIVATE)
            val id = p.getLong("son_numara", 0L) + 1
            p.edit().putLong("son_numara", id).apply()
            yaz(File(numara(), "%08d.json".format(id)),
                JSONObject().put("MID", mid).put("NUMARA", no).put("SIL", 1).put("_zaman", System.currentTimeMillis()))
        }
        return 1
    }

    private fun taslakId(uri: Uri): String? {
        val s = uri.pathSegments
        return if (s.size == 2 && s[0] == "gorusme" && s[1].all { it.isDigit() }) s[1] else null
    }

    override fun getType(uri: Uri): String? = null
}
