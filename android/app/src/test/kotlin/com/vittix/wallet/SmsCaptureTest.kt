package com.vittix.wallet

import android.content.Context
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.Collections
import java.util.concurrent.Callable
import java.util.concurrent.Executors

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28], manifest = Config.NONE)
class SmsCaptureTest {
    private lateinit var context: Context
    private lateinit var path: File
    private var time = 2_000_000_000_000L
    private fun entry(index: Int = 0, body: String = "Your account debited INR 100.00; ref $index") =
        CapturedSms("old-id-$index", "VM-HDFCBK", body, time)
    private fun store(file: AtomicFile = AtomicFile(path)) = SmsCaptureStore(context, { time }, file)

    @Before fun prepare() {
        context = RuntimeEnvironment.getApplication()
        path = File(context.noBackupFilesDir, "sms_capture_queue.json")
        AtomicFile(path).delete()
        context.getSharedPreferences("sms_capture_queue", Context.MODE_PRIVATE).edit().clear().commit()
    }

    @Test fun requiresKnownSenderAndCompletedMoneyMovement() {
        assertTrue(SmsCapturePolicy.accepts("VM-HDFCBK-S", "Your a/c debited Rs.100.00 via UPI"))
        assertTrue(SmsCapturePolicy.accepts("SBIUPI", "INR 50 credited to your account"))
        for ((sender, body) in listOf(
            "+919876543210" to "INR 100 debited", "UNKNOWN" to "INR 100 debited",
            "EVILHDFCBK" to "INR 100 debited", "VM-HDFCBK-EVIL" to "INR 100 debited",
            "VM-HDFCBK" to "OTP 123456 for payment INR 100",
            "VM-HDFCBK" to "You are eligible for an offer INR 100 credited",
            "VM-HDFCBK" to "Get INR 100 credited to your account on first recharge",
            "VM-HDFCBK" to "INR 100 will be credited after your next purchase",
            "VM-HDFCBK" to "Reminder: payment due INR 100",
            "VM-HDFCBK" to "UPI payment INR 100 pending",
            "VM-HDFCBK" to "Available balance INR 100",
            "VM-HDFCBK" to "Your account debited yesterday",
        )) assertFalse("$sender: $body", SmsCapturePolicy.accepts(sender, body))
    }

    @Test fun assemblesMultipartBeforeFilteringAndRejectsOversize() {
        val captured = assembleCapturedSms(listOf(
            SmsPart("VM-HDFCBK", "Your account deb", time),
            SmsPart("VM-HDFCBK", "ited INR 100", time),
        ))
        assertEquals(1, captured.size)
        assertEquals("Your account debited INR 100", captured.single().body)
        assertTrue(assembleCapturedSms(listOf(SmsPart("VM-HDFCBK", "x".repeat(4097), time))).isEmpty())
    }

    @Test fun deduplicatesAndCapsNewestEntries() {
        val queue = store()
        for (i in 0..204) { time++; queue.append(entry(i)) }
        queue.append(entry(204))
        val items = queue.pullAll()
        assertEquals(200, items.size)
        assertTrue((items.first()["body"] as String).endsWith("ref 5"))
        assertTrue(queue.pullAll().isEmpty())
    }

    @Test fun expiresAndRejectsFutureTimestamps() {
        val queue = store()
        queue.append(entry())
        queue.append(entry(1).copy(date = time + 600_000))
        time += SmsCapturePolicy.MAX_AGE_MS + 1
        assertTrue(queue.pullAll().isEmpty())
    }

    @Test fun queueIsBoundedByEncodedBytes() {
        val queue = store()
        for (i in 0..199) queue.append(entry(i, "INR 10 debited ref $i " + "字".repeat(4000)))
        assertTrue(path.length() <= SmsCapturePolicy.MAX_QUEUE_BYTES)
        val items = queue.pullAll()
        assertTrue(items.isNotEmpty())
        assertTrue(items.size < 200)
    }

    @Test fun migratesOnlyRetainedMatchingLegacyEntries() {
        val legacy = JSONArray().put(json(entry())).put(json(entry(1).copy(address = "+919999999999")))
            .put(json(entry(2).copy(date = time - SmsCapturePolicy.MAX_AGE_MS - 1)))
        val prefs = context.getSharedPreferences("sms_capture_queue", Context.MODE_PRIVATE)
        prefs.edit().putString("pending_sms", legacy.toString()).commit()
        assertEquals(1, store().pullAll().size)
        assertFalse(prefs.contains("pending_sms"))
        assertTrue(store().pullAll().isEmpty())
    }

    @Test fun failedWriteRestoresPriorCommittedQueue() {
        store().append(entry())
        val failing = object : AtomicFile(path) {
            override fun finishWrite(stream: FileOutputStream?) { throw IOException("injected before commit") }
        }
        try { store(failing).append(entry(1)); fail("expected injected write failure") } catch (_: IOException) { }
        val items = store().pullAll()
        assertEquals(1, items.size)
        assertTrue((items.single()["body"] as String).endsWith("ref 0"))
    }

    @Test fun failedLegacyMigrationKeepsLegacyData() {
        val prefs = context.getSharedPreferences("sms_capture_queue", Context.MODE_PRIVATE)
        prefs.edit().putString("pending_sms", JSONArray().put(json(entry())).toString()).commit()
        val failing = object : AtomicFile(path) {
            override fun startWrite(): FileOutputStream { throw IOException("injected") }
        }
        try { store(failing).pullAll(); fail("expected migration failure") } catch (_: IOException) { }
        assertTrue(prefs.contains("pending_sms"))
        assertEquals(1, store().pullAll().size)
    }

    @Test fun concurrentStoreInstancesDoNotLoseAppendsOrDuplicatePulls() {
        val seen = Collections.synchronizedList(mutableListOf<String>())
        val pool = Executors.newFixedThreadPool(8)
        try {
            val jobs = (0 until 80).map { i -> Callable {
                store().append(entry(i))
                if (i % 5 == 0) seen.addAll(store().pullAll().map { it["id"] as String })
            } }
            pool.invokeAll(jobs).forEach { it.get() }
            seen.addAll(store().pullAll().map { it["id"] as String })
            assertEquals(80, seen.size)
            assertEquals(80, seen.toSet().size)
        } finally { pool.shutdownNow() }
    }

    @Test fun corruptQueueFailsClosedWithoutThrowingOrReturningSms() {
        path.writeText("broken JSON")
        assertTrue(store().pullAll().isEmpty())
    }

    private fun json(entry: CapturedSms) = JSONObject().put("id", entry.id)
        .put("address", entry.address).put("body", entry.body).put("date", entry.date)
}
