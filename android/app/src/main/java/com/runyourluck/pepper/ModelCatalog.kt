package com.runyourluck.pepper

data class WhisperModel(
    val id: String,
    val label: String,
    val fileName: String,
    val url: String,
    val params: String,
    val size: String,
    val memory: String,
    val note: String,
    val speed: Float,
    val accuracy: Float,
)

object ModelCatalog {
    val TINY = WhisperModel(
        id = "tiny-q5",
        label = "Tiny",
        fileName = "ggml-tiny-q5_1.bin",
        url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny-q5_1.bin",
        params = "39M",
        size = "~31 MB",
        memory = "~200 MB",
        note = "Best fit for an older phone. Fast, and the default.",
        speed = 1.0f,
        accuracy = 0.48f,
    )
    val BASE = WhisperModel(
        id = "base-q5",
        label = "Base",
        fileName = "ggml-base-q5_1.bin",
        url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base-q5_1.bin",
        params = "74M",
        size = "~57 MB",
        memory = "~350 MB",
        note = "Clearer on accents and names. Use this if the phone has 3 GB of RAM or more.",
        speed = 0.72f,
        accuracy = 0.68f,
    )
    val SMALL = WhisperModel(
        id = "small-q5",
        label = "Small",
        fileName = "ggml-small-q5_1.bin",
        url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small-q5_1.bin",
        params = "244M",
        size = "~181 MB",
        memory = "~700 MB",
        note = "Stronger accuracy. Slow, and tight, on phones with 2 GB of RAM.",
        speed = 0.40f,
        accuracy = 0.84f,
    )

    val all = listOf(TINY, BASE, SMALL)

    fun byId(id: String): WhisperModel = all.firstOrNull { it.id == id } ?: TINY
}
