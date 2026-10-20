package dev.grzyb.peercat

import android.app.Application
import androidx.work.Configuration

/** Peercat's process, which starts WorkManager only once it is first used. */
class PeercatApplication : Application(), Configuration.Provider {
    override val workManagerConfiguration: Configuration
        get() = Configuration.Builder().build()
}
