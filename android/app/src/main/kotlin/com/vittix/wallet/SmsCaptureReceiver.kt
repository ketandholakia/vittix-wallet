package com.vittix.wallet

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony

class SmsCaptureReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return

        val entries = assembleCapturedSms(
            Telephony.Sms.Intents.getMessagesFromIntent(intent).map { message ->
                SmsPart(message.originatingAddress.orEmpty(), message.messageBody.orEmpty(), message.timestampMillis)
            }
        )
        if (entries.isEmpty()) return
        val pending = goAsync()
        val appContext = context.applicationContext
        if (!SmsCaptureIo.submit {
            try {
                val store = SmsCaptureStore(appContext)
                entries.forEach(store::append)
            } catch (_: Exception) {
                // Never log message content; failed writes preserve the old queue.
            } finally {
                pending.finish()
            }
        }) {
            pending.finish()
        }
    }
}
