package com.vittix.wallet

import android.content.Context
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException
import java.io.FileOutputStream

data class CapturedSms(
    val id: String,
    val address: String,
    val body: String,
    val date: Long,
)

class SmsCaptureStore internal constructor(
    context: Context,
    private val now: () -> Long = System::currentTimeMillis,
    private val file: AtomicFile = AtomicFile(File(context.noBackupFilesDir, "sms_capture_queue.json")),
) {
    private val prefs = context.getSharedPreferences("sms_capture_queue", Context.MODE_PRIVATE)
    fun append(entry: CapturedSms) = synchronized(lock) {
        write(retained(read() + entry, now()))
    }

    fun pullAll(): List<Map<String, Any?>> = synchronized(lock) {
        val items = retained(read(), now())
        // Durable clear before return; a crash afterwards still needs a future
        // delivery acknowledgment protocol (same destructive pull semantics).
        write(emptyList())
        items.map { entry -> mapOf(
            "id" to entry.id, "address" to entry.address,
            "body" to entry.body, "date" to entry.date,
        ) }
    }

    private fun retained(entries: List<CapturedSms>, time: Long): List<CapturedSms> {
        val result = entries.filter {
            it.date >= time - SmsCapturePolicy.MAX_AGE_MS && it.date <= time + 5 * 60 * 1000 &&
                SmsCapturePolicy.accepts(it.address, it.body)
        }.map { it.copy(id = SmsCapturePolicy.id(it.address, it.date, it.body)) }
            .distinctBy { it.id }.sortedBy { it.date }.takeLast(SmsCapturePolicy.MAX_ENTRIES).toMutableList()
        while (encode(result).size > SmsCapturePolicy.MAX_QUEUE_BYTES && result.isNotEmpty()) {
            result.removeAt(0)
        }
        return result
    }

    private fun read(): List<CapturedSms> {
        val raw = try {
            file.openRead().use { it.readBytes().toString(Charsets.UTF_8) }
        } catch (_: FileNotFoundException) {
            // A committed [] file is authoritative, even if legacy removal fails.
            prefs.getString("pending_sms", null) ?: return emptyList()
        }
        val array = try { JSONArray(raw) } catch (_: JSONException) { return emptyList() }
        return (0 until array.length()).mapNotNull { i ->
            val item = array.optJSONObject(i) ?: return@mapNotNull null
            CapturedSms(item.optString("id"), item.optString("address"), item.optString("body"), item.optLong("date"))
        }
    }

    private fun encode(entries: List<CapturedSms>): ByteArray = JSONArray().apply {
        entries.forEach { put(it.toJson()) }
    }.toString().toByteArray(Charsets.UTF_8)

    private fun write(entries: List<CapturedSms>) {
        var stream: FileOutputStream? = null
        try {
            stream = file.startWrite()
            stream.write(encode(entries))
            file.finishWrite(stream)
        } catch (error: Exception) {
            file.failWrite(stream)
            throw error
        }
        // Remove old unfiltered SMS only after the authoritative file is durable.
        prefs.edit().remove("pending_sms").commit()
    }

    companion object { private val lock = Any() }
}

private fun CapturedSms.toJson(): JSONObject = JSONObject()
    .put("id", id)
    .put("address", address)
    .put("body", body)
    .put("date", date)
