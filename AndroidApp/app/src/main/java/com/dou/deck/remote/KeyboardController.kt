package com.dou.deck.remote

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import com.dou.deck.protocol.Graphemes
import com.dou.deck.protocol.KeyboardMessage
import com.dou.deck.protocol.KeyboardMessage.Modifier
import com.dou.deck.protocol.ShortcutKeys
import com.dou.deck.protocol.TextDiff
import com.dou.deck.timer.Haptics

/**
 * Types on the receiver from the phone's own keyboard, so every input
 * language, gesture typing and voice typing work as they do anywhere else.
 * A port of `KeyboardController.swift`.
 *
 * A hidden text field collects what the IME produces. Each change is compared
 * with what the receiver already has and sent as "backspace N, then type this"
 * (`kbd:e:`), which covers plain typing, Hangul composing in place, and
 * suggestions or voice typing revising their own words.
 *
 * The hidden field always starts with an invisible sentinel character, so the
 * IME has something to delete: when Backspace removes the sentinel, the
 * presenter wants to delete on the receiver past what was typed here.
 */
class KeyboardController(private val haptics: Haptics) {

    /** True while the keyboard is up. */
    var isActive by mutableStateOf(false); private set

    /** Modifiers held for the next key only. */
    var armed by mutableStateOf<Set<Modifier>>(emptySet()); private set

    /** Text typed since the receiver's caret last moved; shown back to the presenter. */
    var draft by mutableStateOf(""); private set

    /** True while the message box is open: text reaches the receiver only when sent. */
    var isComposing by mutableStateOf(false); private set

    /** What is in the message box. */
    var message by mutableStateOf(TextFieldValue("")); private set

    /** The hidden capture field's value (sentinel + draft). */
    var captureValue by mutableStateOf(emptyCapture()); private set

    /** Where keyboard messages go. */
    var send: ((KeyboardMessage) -> Unit)? = null

    // MARK: - Session

    fun open() {
        if (isActive) return
        resetDraft()
        armed = emptySet()
        isComposing = false
        isActive = true
        send?.invoke(KeyboardMessage.Session(true))
    }

    fun close() {
        if (!isActive) return
        isActive = false
        isComposing = false
        armed = emptySet()
        message = TextFieldValue("")
        resetDraft()
        send?.invoke(KeyboardMessage.Session(false))
    }

    /** The hide key on the keyboard bar. */
    fun dismiss() {
        haptics.key()
        close()
    }

    // MARK: - Keys

    /**
     * A key from the bar above the keyboard. The arrow pad keeps the armed
     * modifiers while held, so ⇧ can select a run of text.
     */
    fun press(key: KeyboardMessage.Key, keepModifiers: Boolean = false, isRepeat: Boolean = false) {
        send?.invoke(KeyboardMessage.KeyPress(key, armed))
        if (!keepModifiers) armed = emptySet()
        resetDraft()
        if (isRepeat) haptics.selection() else haptics.key()
    }

    fun toggle(modifier: Modifier) {
        armed = if (modifier in armed) armed - modifier else armed + modifier
        // Start clean so the next character arrives on its own rather than
        // merged into a syllable that is still composing.
        if (armed.isNotEmpty()) resetDraft()
        haptics.key()
    }

    fun releaseModifiers() {
        armed = emptySet()
    }

    /** The receiver's caret may be elsewhere now (a click), so earlier text can't be revised. */
    fun caretMoved() = resetDraft()

    private fun resetDraft() {
        draft = ""
        captureValue = emptyCapture()
    }

    // MARK: - Message box

    /** Switches between typing straight onto the receiver and the message box. */
    fun toggleCompose() {
        if (!isActive) return
        isComposing = !isComposing
        armed = emptySet()
        resetDraft()
        haptics.key()
    }

    /** Types the message on the receiver in one go. With nothing written, it is Return. */
    fun sendMessage() {
        if (!isActive) return
        if (message.text.isEmpty()) {
            returnPressed()
        } else {
            send?.invoke(KeyboardMessage.Edit(0, message.text))
            message = TextFieldValue("")
        }
        haptics.key()
    }

    /** The message box changed. With modifiers armed, one typed character is a shortcut. */
    fun onMessageChanged(value: TextFieldValue) {
        if (armed.isNotEmpty() && value.text.length > message.text.length) {
            val inserted = insertedText(message.text, value.text)
            if (inserted != null && Graphemes.count(inserted) == 1) {
                sendShortcut(inserted)
                return
            }
        }
        message = value
    }

    /** Backspace in an empty message box deletes on the receiver instead. */
    fun messageBackspaceWhenEmpty() {
        if (message.text.isEmpty()) deletePressed()
    }

    // MARK: - Hidden field events

    fun onCaptureChanged(value: TextFieldValue) {
        if (!isActive || isComposing) {
            captureValue = emptyCapture()
            return
        }
        val text = value.text
        if (!text.startsWith(SENTINEL)) {
            // Backspace took the sentinel: nothing of ours is left to remove
            val rest = text.replace(SENTINEL, "")
            if (rest.isEmpty()) {
                deletePressed()
                resetDraft()
            } else {
                textChanged(rest)
                captureValue = TextFieldValue(SENTINEL + draft, TextRange(SENTINEL.length + draft.length))
            }
            return
        }
        // Keep the caret at the end: only the tail can be revised remotely
        val typed = text.substring(SENTINEL.length)
        textChanged(typed)
        captureValue = if (typed == draft) {
            value.copy(selection = TextRange(text.length))
        } else {
            emptyCapture()
        }
    }

    private fun textChanged(text: String) {
        if (text == draft) return
        if (armed.isNotEmpty()) {
            if (Graphemes.count(text) == 1 && draft.isEmpty()) {
                sendShortcut(text)
                return
            }
            armed = emptySet()
        }
        val edit = TextDiff.edit(draft, text) ?: return
        draft = text
        send?.invoke(edit)
    }

    private fun sendShortcut(character: String) {
        send?.invoke(KeyboardMessage.Shortcut(ShortcutKeys.latinKey(character), armed))
        haptics.key()
        armed = emptySet()
        resetDraft()
    }

    /** Backspace past everything typed here. */
    private fun deletePressed() {
        if (!isActive) return
        if (armed.isNotEmpty()) {
            send?.invoke(KeyboardMessage.KeyPress(KeyboardMessage.Key.DELETE, armed))
            haptics.key()
            armed = emptySet()
            resetDraft()
            return
        }
        // Nothing of ours left to remove: delete on the receiver regardless
        send?.invoke(KeyboardMessage.Edit(1, ""))
    }

    /** The IME's action key (Send / Enter). */
    fun returnPressed() {
        // Plain typing is left to the phone keyboard's own vibration setting
        if (armed.isNotEmpty()) haptics.key()
        send?.invoke(KeyboardMessage.KeyPress(KeyboardMessage.Key.RETURN, armed))
        armed = emptySet()
        resetDraft()
    }

    companion object {
        /** Zero-width space: gives Backspace something to delete in an "empty" field. */
        const val SENTINEL = "​"

        fun emptyCapture() = TextFieldValue(SENTINEL, TextRange(SENTINEL.length))

        /** The text added to `old` to make `new`, if `new` is `old` with one insertion. */
        fun insertedText(old: String, new: String): String? {
            var prefix = 0
            while (prefix < old.length && prefix < new.length && old[prefix] == new[prefix]) prefix++
            var suffix = 0
            while (suffix < old.length - prefix && suffix < new.length - prefix &&
                old[old.length - 1 - suffix] == new[new.length - 1 - suffix]
            ) suffix++
            if (prefix + suffix != old.length) return null
            return new.substring(prefix, new.length - suffix)
        }
    }
}
