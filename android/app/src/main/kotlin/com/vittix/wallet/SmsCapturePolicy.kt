package com.vittix.wallet

import java.security.MessageDigest
import java.util.Locale

/** Conservative capture gate. Sender headers are a filter, not authentication. */
internal object SmsCapturePolicy {
    const val MAX_ENTRIES = 200
    const val MAX_MESSAGE_CHARS = 4096
    const val MAX_QUEUE_BYTES = 1024 * 1024
    const val MAX_AGE_MS = 7L * 24 * 60 * 60 * 1000
    private val senderHeaders = setOf(
        "HDFC", "HDFCBK", "HDFCBN", "HDFCCC", "HDFCBANK",
        "ICICI", "ICICIB", "ICICIT", "ICICBK", "ICICIBANK",
        "SBIINB", "SBIPSG", "SBIUPI", "SBICRD", "SBIPAY",
        "AXISBK", "AXISBANK", "KOTAKB", "KOTAK", "PNBSMS", "BOBTXN",
        "BOIIND", "IDFCFB", "CANBNK", "UNIONB", "YESBNK", "INDUSB",
        "PAYTMB", "PAYTM", "PHONEPE", "GPAY",
    )
    private val amount = Regex("(?:₹|rs\\.?|inr)\\s*[0-9][0-9,]*(?:\\.[0-9]{1,2})?", RegexOption.IGNORE_CASE)
    private val completed = Regex(
        "\\b(?:debited|credited|spent|paid|received|withdrawn|transferred|deducted)\\b|" +
            "\\b(?:payment|transaction)\\b.{0,48}\\b(?:successful|completed)\\b",
        RegexOption.IGNORE_CASE,
    )
    private val excluded = Regex(
        "\\b(?:otp|one[ -]time password|offers?|eligible|reminder|pending|failed|declined)\\b|" +
            "\\b(?:payment due|minimum due|due date|pre[ -]approved|apply now|will be credited)\\b|" +
            "\\b(?:get|earn|win)\\b.{0,48}\\b(?:credited|cashback|rewards?)\\b",
        RegexOption.IGNORE_CASE,
    )

    fun accepts(address: String, body: String): Boolean {
        val header = address.trim().uppercase(Locale.ROOT)
            .replace(Regex("^[A-Z]{2}-"), "")
            .replace(Regex("-[STPG]$"), "")
        return header in senderHeaders && body.length in 1..MAX_MESSAGE_CHARS &&
            amount.containsMatchIn(body) && completed.containsMatchIn(body) &&
            !excluded.containsMatchIn(body)
    }

    fun id(address: String, date: Long, body: String): String =
        MessageDigest.getInstance("SHA-256")
            .digest("$address|$date|$body".toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }
}

internal data class SmsPart(val address: String, val body: String, val date: Long)

/** Multipart PDUs in one broadcast are in framework order. */
internal fun assembleCapturedSms(parts: List<SmsPart>): List<CapturedSms> =
    parts.groupBy { it.address }.mapNotNull { (address, segments) ->
        if (segments.sumOf { it.body.length } > SmsCapturePolicy.MAX_MESSAGE_CHARS) null else {
            val body = segments.joinToString("") { it.body }
            val date = segments.minOf { it.date }
            if (!SmsCapturePolicy.accepts(address, body)) null else
                CapturedSms(SmsCapturePolicy.id(address, date, body), address, body, date)
        }
    }
