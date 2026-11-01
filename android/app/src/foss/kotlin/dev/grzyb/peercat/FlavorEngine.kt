package dev.grzyb.peercat

import android.content.Context
import io.flutter.embedding.engine.FlutterEngine

/** What a build adds to Flutter's engine; the build without ads adds nothing. */
object FlavorEngine {
    /**
     * Prepares the engine of Peercat's screen.
     *
     * @param engine the engine.
     * @param context the screen.
     */
    fun configure(engine: FlutterEngine, context: Context) = Unit

    /**
     * Undoes [configure] when the screen lets go of the engine.
     *
     * @param engine the engine.
     */
    fun cleanUp(engine: FlutterEngine) = Unit
}
