package com.prompt2app.diary100

import java.io.BufferedOutputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.util.zip.Inflater

/** 增量更新：已安装的 APK + 补丁（P2APAT01，由官网 scripts/apk_patch.py 生成）= 新 APK。返回新文件的 SHA-256。 */
object ApkPatch {
    fun apply(oldFile: File, patchFile: File, outFile: File): String {
        val p = patchFile.readBytes()
        check(String(p, 0, 8, Charsets.US_ASCII) == "P2APAT01") { "not a patch" }
        val head = ByteBuffer.wrap(p, 8, 40).order(ByteOrder.LITTLE_ENDIAN)
        val newSize = head.long
        val n = head.long
        val lc = head.long.toInt()
        val ld = head.long.toInt()
        val le = head.long.toInt()
        val ctrl = ByteBuffer.wrap(inflate(p, 48, lc)).order(ByteOrder.LITTLE_ENDIAN)
        val diff = java.util.zip.InflaterInputStream(java.io.ByteArrayInputStream(p, 48 + lc, ld), Inflater(), 65536)
        val extra = java.util.zip.InflaterInputStream(java.io.ByteArrayInputStream(p, 48 + lc + ld, le), Inflater(), 65536)
        val md = MessageDigest.getInstance("SHA-256")
        val buf = ByteArray(65536)
        var op = 0L
        var written = 0L
        java.io.RandomAccessFile(oldFile, "r").use { raf ->
            val oldSize = raf.length()
            val old = raf.channel.map(java.nio.channels.FileChannel.MapMode.READ_ONLY, 0, oldSize)
            BufferedOutputStream(FileOutputStream(outFile), 65536).use { out ->
                for (i in 0 until n) {
                    val x = ctrl.long
                    val y = ctrl.long
                    val z = ctrl.long
                    check(x >= 0 && y >= 0) { "bad control" }
                    var k = 0L
                    while (k < x) {
                        val c = minOf(buf.size.toLong(), x - k).toInt()
                        readFully(diff, buf, c)
                        for (j in 0 until c) {
                            val o = op + k + j
                            if (o >= 0 && o < oldSize) buf[j] = (buf[j] + old.get(o.toInt())).toByte()
                        }
                        out.write(buf, 0, c)
                        md.update(buf, 0, c)
                        k += c
                    }
                    op += x
                    var e = 0L
                    while (e < y) {
                        val c = minOf(buf.size.toLong(), y - e).toInt()
                        readFully(extra, buf, c)
                        out.write(buf, 0, c)
                        md.update(buf, 0, c)
                        e += c
                    }
                    op += z
                    written += x + y
                }
            }
        }
        check(written == newSize) { "size $written != $newSize" }
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    private fun inflate(src: ByteArray, off: Int, len: Int): ByteArray {
        val inf = Inflater()
        inf.setInput(src, off, len)
        val out = ByteArrayOutputStream(maxOf(len * 2, 1024))
        val buf = ByteArray(65536)
        while (!inf.finished()) {
            val n = inf.inflate(buf)
            if (n == 0 && (inf.needsInput() || inf.needsDictionary())) error("truncated")
            out.write(buf, 0, n)
        }
        inf.end()
        return out.toByteArray()
    }

    private fun readFully(src: java.io.InputStream, buf: ByteArray, len: Int) {
        var got = 0
        while (got < len) {
            val n = src.read(buf, got, len - got)
            check(n > 0) { "truncated" }
            got += n
        }
    }

    fun sha256(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        val buf = ByteArray(65536)
        file.inputStream().use { s ->
            while (true) {
                val n = s.read(buf)
                if (n < 0) break
                md.update(buf, 0, n)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }
}
