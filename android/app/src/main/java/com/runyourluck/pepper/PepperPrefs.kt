package com.runyourluck.pepper

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

data class SavedTranscript(
    val text: String,
    val model: String,
    val language: String,
    val durationSec: Double,
    val createdAt: Long,
)

class PepperPrefs(private val context: Context) {
    private val prefs = context.getSharedPreferences("pepper", Context.MODE_PRIVATE)

    var flavor: Flavor
        get() = Flavor.fromId(prefs.getString("flavor", Flavor.MOCHA.id))
        set(value) { prefs.edit().putString("flavor", value.id).apply() }

    var modelId: String
        get() = prefs.getString("model", ModelCatalog.TINY.id) ?: ModelCatalog.TINY.id
        set(value) { prefs.edit().putString("model", value).apply() }

    var language: String
        get() = prefs.getString("language", "en") ?: "en"
        set(value) { prefs.edit().putString("language", value).apply() }

    var autoStop: Boolean
        get() = prefs.getBoolean("autoStop", true)
        set(value) { prefs.edit().putBoolean("autoStop", value).apply() }

    fun loadHistory(): MutableList<SavedTranscript> {
        val file = historyFile()
        if (!file.exists()) return mutableListOf()
        return try {
            val arr = JSONArray(file.readText())
            MutableList(arr.length()) { i ->
                val o = arr.getJSONObject(i)
                SavedTranscript(
                    text = o.getString("text"),
                    model = o.optString("model"),
                    language = o.optString("language"),
                    durationSec = o.optDouble("duration"),
                    createdAt = o.optLong("createdAt"),
                )
            }
        } catch (_: Exception) {
            mutableListOf()
        }
    }

    fun saveHistory(items: List<SavedTranscript>) {
        val arr = JSONArray()
        items.take(40).forEach { item ->
            arr.put(
                JSONObject()
                    .put("text", item.text)
                    .put("model", item.model)
                    .put("language", item.language)
                    .put("duration", item.durationSec)
                    .put("createdAt", item.createdAt)
            )
        }
        historyFile().writeText(arr.toString())
    }

    private fun historyFile(): File = File(context.filesDir, "history.json")
}
