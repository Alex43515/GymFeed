package com.flutterflow.gymfeedofficial

import android.media.MediaDataSource
import java.io.IOException

/** In-memory speech only; no file, URL, or persistent audio cache. */
class LiveCoachAudio(@Volatile private var bytes: ByteArray) : MediaDataSource() {
    override fun getSize(): Long = bytes.size.toLong()
    override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
        val data = bytes
        if (position < 0 || offset < 0 || size < 0 || size > buffer.size - offset)
            throw IOException("Invalid speech buffer range")
        if (size == 0) return 0
        if (position >= data.size) return -1
        val count = minOf(size, data.size - position.toInt())
        data.copyInto(buffer, offset, position.toInt(), position.toInt() + count)
        return count
    }
    override fun close() { bytes = ByteArray(0) }
}
