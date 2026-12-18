package com.dou.deck

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.edit
import com.dou.deck.protocol.SnapStrength
import com.dou.deck.protocol.StripKey

/** Which hand holds the phone. The arcs pivot around that thumb. */
enum class Handedness(val raw: String, val label: String) {
    LEFT("left", "Left"), RIGHT("right", "Right");

    companion object {
        fun from(raw: String?): Handedness = entries.firstOrNull { it.raw == raw } ?: RIGHT
    }
}

/** What moves the receiver's cursor while the pointer button is held. */
enum class PointerMode(val raw: String, val label: String) {
    /** Point the phone, like a laser pointer. */
    AIM("aim", "Aim"),
    /** Slide the thumb across the screen. */
    TRACKPAD("trackpad", "Trackpad");

    companion object {
        fun from(raw: String?): PointerMode = entries.firstOrNull { it.raw == raw } ?: AIM
    }
}

/**
 * How hard the phone taps back. One setting covers the controls, another the
 * tap when the cursor snaps onto a button. Timer alerts are not affected.
 */
enum class HapticStrength(val raw: String, val label: String) {
    OFF("off", "Off"), LIGHT("light", "Light"), MEDIUM("medium", "Medium"), STRONG("strong", "Strong");

    companion object {
        fun from(raw: String?): HapticStrength = entries.firstOrNull { it.raw == raw } ?: MEDIUM
    }
}

/**
 * User settings, persisted in SharedPreferences and mirrored in Compose state
 * so screens update as soon as a value changes. Keys match the iOS
 * `@AppStorage` names.
 */
class Prefs(context: Context) {
    private val prefs: SharedPreferences = context.getSharedPreferences("deck", Context.MODE_PRIVATE)

    var onboardingCompleted by stored(prefs.getBoolean(KEY_ONBOARDING, false)) { prefs.edit { putBoolean(KEY_ONBOARDING, it) } }
    var hand by stored(Handedness.from(prefs.getString("handedness", null))) { prefs.edit { putString("handedness", it.raw) } }
    var nextClicks by stored(prefs.getBoolean("nextButtonClicks", false)) { prefs.edit { putBoolean("nextButtonClicks", it) } }
    var pointerMode by stored(PointerMode.from(prefs.getString("pointerMode", null))) { prefs.edit { putString("pointerMode", it.raw) } }
    var pointerSensitivity by stored(prefs.getFloat("pointerSensitivity", 1f).toDouble()) { prefs.edit { putFloat("pointerSensitivity", it.toFloat()) } }
    var pointerSpotlight by stored(prefs.getBoolean("pointerSpotlight", true)) { prefs.edit { putBoolean("pointerSpotlight", it) } }
    var pointerSnap by stored(prefs.getBoolean("pointerSnap", true)) { prefs.edit { putBoolean("pointerSnap", it) } }
    var snapStrength by stored(SnapStrength.from(prefs.getString(SnapStrength.STORAGE_KEY, null))) { prefs.edit { putString(SnapStrength.STORAGE_KEY, it.raw) } }
    var hapticStrength by stored(HapticStrength.from(prefs.getString("hapticStrength", null))) { prefs.edit { putString("hapticStrength", it.raw) } }
    var snapHapticStrength by stored(HapticStrength.from(prefs.getString("pointerSnapHapticStrength", null))) { prefs.edit { putString("pointerSnapHapticStrength", it.raw) } }
    var stripKeys by stored(prefs.getString(StripKey.STORAGE_KEY, null) ?: StripKey.DEFAULT_STORED) { prefs.edit { putString(StripKey.STORAGE_KEY, it) } }
    var hasSeenRemoteTips by stored(prefs.getBoolean("hasSeenRemoteTips", false)) { prefs.edit { putBoolean("hasSeenRemoteTips", it) } }

    /** Raw values of the arc buttons hidden in arrange mode. */
    var hiddenControls by stored(prefs.getStringSet("arcHiddenButtons", emptySet())!!.toSet()) {
        prefs.edit { putStringSet("arcHiddenButtons", it) }
    }

    /** Arranged button positions, normalized to the arc layout: "id=x,y;id=x,y". */
    var arcPositions by stored(prefs.getString("arcButtonPositions", "") ?: "") { prefs.edit { putString("arcButtonPositions", it) } }

    private fun <T> stored(initial: T, save: (T) -> Unit) = StoredState(initial, save)

    class StoredState<T>(initial: T, private val save: (T) -> Unit) {
        private var state by mutableStateOf(initial)
        operator fun getValue(thisRef: Any?, property: kotlin.reflect.KProperty<*>): T = state
        operator fun setValue(thisRef: Any?, property: kotlin.reflect.KProperty<*>, value: T) {
            if (state == value) return
            state = value
            save(value)
        }
    }

    companion object {
        const val KEY_ONBOARDING = "hasCompletedOnboarding"
    }
}
