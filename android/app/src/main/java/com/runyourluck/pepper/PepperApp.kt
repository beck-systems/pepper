package com.runyourluck.pepper

import android.app.Application

class PepperApp : Application() {
    lateinit var engine: WhisperEngine
        private set

    override fun onCreate() {
        super.onCreate()
        engine = WhisperEngine(this)
    }
}
