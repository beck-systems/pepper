package com.runyourluck.pepper

object WhisperNative {
    init {
        System.loadLibrary("pepperwhisper")
    }

    external fun init(modelPath: String): Boolean
    external fun free()
    external fun transcribe(audio: FloatArray, language: String, threads: Int): String
}
