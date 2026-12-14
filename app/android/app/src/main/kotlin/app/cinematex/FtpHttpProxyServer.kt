package app.cinematex

import android.util.Log
import java.io.BufferedInputStream
import java.io.BufferedReader
import java.io.BufferedWriter
import java.io.IOException
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URLDecoder
import java.nio.charset.StandardCharsets
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.min

/**
 * Minimal loopback HTTP/1.1 Range proxy (`127.0.0.1`) that streams `ftp://`
 * media from the local Freebox server to Media3 ExoPlayer with `REST` seek.
 */
class FtpHttpProxyServer {
    private val urls = ConcurrentHashMap<String, String>()
    private val nextId = AtomicInteger(1)
    private val executor: ExecutorService = Executors.newCachedThreadPool()

    @Volatile
    private var serverSocket: ServerSocket? = null

    @Volatile
    private var port: Int = -1

    @Synchronized
    fun ensureStarted(): Int {
        if (port > 0 && serverSocket?.isClosed == false) return port
        val socket = ServerSocket(0, 16, InetAddress.getByName("127.0.0.1"))
        serverSocket = socket
        port = socket.localPort
        executor.execute { acceptLoop(socket) }
        return port
    }

    fun registerUrl(ftpUrl: String): String {
        val localPort = ensureStarted()
        val id = nextId.getAndIncrement().toString()
        urls[id] = ftpUrl
        return "http://127.0.0.1:$localPort/stream/$id"
    }

    fun unregisterUrl(httpUrl: String) {
        val id = httpUrl.substringAfterLast("/stream/", "")
        if (id.isNotEmpty()) {
            urls.remove(id)
        }
    }

    @Synchronized
    fun stop() {
        urls.clear()
        port = -1
        try {
            serverSocket?.close()
        } catch (_: IOException) {
        }
        serverSocket = null
        executor.shutdownNow()
    }

    private fun acceptLoop(server: ServerSocket) {
        while (!server.isClosed) {
            try {
                val client = server.accept()
                executor.execute { handleClient(client) }
            } catch (_: IOException) {
                break
            }
        }
    }

    private fun handleClient(client: Socket) {
        client.use { socket ->
            socket.soTimeout = 30_000
            val reader = BufferedReader(
                InputStreamReader(socket.getInputStream(), StandardCharsets.US_ASCII),
            )
            val requestLine = reader.readLine() ?: return
            val parts = requestLine.split(" ")
            if (parts.size < 2) return
            val method = parts[0].uppercase(Locale.ROOT)
            val path = parts[1]

            var rangeHeader: String? = null
            while (true) {
                val line = reader.readLine() ?: break
                if (line.isEmpty()) break
                if (line.startsWith("Range:", ignoreCase = true)) {
                    rangeHeader = line.substringAfter(":").trim()
                }
            }

            val id = path.substringAfter("/stream/", "").substringBefore("?")
            val ftpUrl = urls[id]
            val out = socket.getOutputStream()
            if (ftpUrl == null || (method != "GET" && method != "HEAD")) {
                out.write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n".toByteArray())
                out.flush()
                return
            }

            var headersSent = false
            try {
                streamFromFtp(ftpUrl, method, rangeHeader, out) { headersSent = true }
            } catch (e: IOException) {
                Log.w("CinematexFtpProxy", "Stream error: ${e.message}")
                if (!headersSent) {
                    try {
                        out.write(
                            "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray(),
                        )
                        out.flush()
                    } catch (_: IOException) {
                    }
                }
            } catch (e: Exception) {
                Log.e("CinematexFtpProxy", "Unexpected proxy error", e)
                if (!headersSent) {
                    try {
                        out.write(
                            "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray(),
                        )
                        out.flush()
                    } catch (_: IOException) {
                    }
                }
            }
        }
    }

    private fun streamFromFtp(
        ftpUrl: String,
        method: String,
        rangeHeader: String?,
        httpOut: java.io.OutputStream,
        onHeadersSent: () -> Unit,
    ) {
        val parsed = parseFtpUri(ftpUrl)
        FtpConnection(parsed.host, parsed.port).use { ftp ->
            ftp.login(parsed.user, parsed.pass)
            val totalSize = ftp.size(parsed.remotePath)
            val mime = guessMimeType(parsed.remotePath)

            val (start, end, isPartial) = parseRange(rangeHeader, totalSize)
            if (totalSize > 0 && start >= totalSize) {
                val headers = buildString {
                    append("HTTP/1.1 416 Range Not Satisfiable\r\n")
                    append("Content-Range: bytes */$totalSize\r\n")
                    append("Connection: close\r\n\r\n")
                }
                httpOut.write(headers.toByteArray(StandardCharsets.US_ASCII))
                httpOut.flush()
                onHeadersSent()
                return
            }

            val contentLength = if (totalSize > 0) (end - start + 1) else -1L
            val headers = buildString {
                append(if (isPartial) "HTTP/1.1 206 Partial Content\r\n" else "HTTP/1.1 200 OK\r\n")
                append("Content-Type: $mime\r\n")
                append("Accept-Ranges: bytes\r\n")
                if (contentLength >= 0) {
                    append("Content-Length: $contentLength\r\n")
                }
                if (isPartial && totalSize > 0) {
                    append("Content-Range: bytes $start-$end/$totalSize\r\n")
                }
                append("Connection: close\r\n\r\n")
            }
            httpOut.write(headers.toByteArray(StandardCharsets.US_ASCII))
            httpOut.flush()
            onHeadersSent()

            if (method == "HEAD") return

            ftp.openDataStream(parsed.remotePath, start).use { dataSocket ->
                val dataIn = BufferedInputStream(dataSocket.getInputStream(), 65_536)
                val buffer = ByteArray(65_536)
                var remaining = if (contentLength >= 0) contentLength else Long.MAX_VALUE
                while (remaining > 0) {
                    val toRead = min(buffer.size.toLong(), remaining).toInt()
                    val read = dataIn.read(buffer, 0, toRead)
                    if (read <= 0) break
                    httpOut.write(buffer, 0, read)
                    if (contentLength >= 0) {
                        remaining -= read
                    }
                }
                httpOut.flush()
            }
        }
    }

    private data class FtpTarget(
        val host: String,
        val port: Int,
        val user: String,
        val pass: String,
        val remotePath: String,
    )

    private fun parseFtpUri(rawUrl: String): FtpTarget {
        if (!rawUrl.startsWith("ftp://", ignoreCase = true)) {
            throw IOException("Unsupported scheme: $rawUrl")
        }
        val withoutScheme = rawUrl.substring(6)
        val slashIdx = withoutScheme.indexOf('/')
        val authority = if (slashIdx >= 0) withoutScheme.substring(0, slashIdx) else withoutScheme
        val rawPath = if (slashIdx >= 0) withoutScheme.substring(slashIdx) else "/"

        val atIdx = authority.lastIndexOf('@')
        val userInfo = if (atIdx >= 0) authority.substring(0, atIdx) else null
        val hostPort = if (atIdx >= 0) authority.substring(atIdx + 1) else authority

        val (user, pass) = if (!userInfo.isNullOrEmpty()) {
            val colonIdx = userInfo.indexOf(':')
            if (colonIdx >= 0) {
                decode(userInfo.substring(0, colonIdx)) to decode(userInfo.substring(colonIdx + 1))
            } else {
                decode(userInfo) to ""
            }
        } else {
            "anonymous" to "anonymous@"
        }

        val (host, port) = parseHostPort(hostPort)
        if (host.isEmpty()) throw IOException("Missing FTP host")
        val remotePath = decode(rawPath)
        return FtpTarget(host, port, user, pass, remotePath)
    }

    private fun parseHostPort(hostPort: String): Pair<String, Int> {
        if (hostPort.startsWith("[")) {
            val endBracket = hostPort.indexOf(']')
            if (endBracket > 0) {
                val host = hostPort.substring(1, endBracket)
                val portPart = hostPort.substring(endBracket + 1)
                val port = if (portPart.startsWith(":")) {
                    portPart.substring(1).toIntOrNull() ?: 21
                } else {
                    21
                }
                return host to port
            }
        }
        val colonIdx = hostPort.lastIndexOf(':')
        return if (colonIdx > 0) {
            val host = hostPort.substring(0, colonIdx)
            val port = hostPort.substring(colonIdx + 1).toIntOrNull() ?: 21
            host to port
        } else {
            hostPort to 21
        }
    }

    private fun decode(value: String): String {
        if (!value.contains('%')) return value
        return try {
            URLDecoder.decode(value.replace("+", "%2B"), StandardCharsets.UTF_8.name())
        } catch (_: IllegalArgumentException) {
            value
        }
    }

    private fun parseRange(header: String?, totalSize: Long): Triple<Long, Long, Boolean> {
        if (header == null || !header.startsWith("bytes=", ignoreCase = true)) {
            val end = if (totalSize > 0) totalSize - 1 else -1L
            return Triple(0L, end, false)
        }
        val spec = header.substringAfter("=").substringBefore(",").trim()
        val dash = spec.indexOf('-')
        if (dash < 0) {
            val end = if (totalSize > 0) totalSize - 1 else -1L
            return Triple(0L, end, false)
        }
        val startPart = spec.substring(0, dash).trim()
        val endPart = spec.substring(dash + 1).trim()
        val start = startPart.toLongOrNull() ?: 0L
        val rawEnd = endPart.toLongOrNull()
        val end = when {
            rawEnd != null && totalSize > 0 -> min(rawEnd, totalSize - 1)
            rawEnd != null -> rawEnd
            totalSize > 0 -> totalSize - 1
            else -> -1L
        }
        return Triple(start, end, true)
    }

    private fun guessMimeType(path: String): String {
        val lower = path.lowercase(Locale.ROOT)
        return when {
            lower.endsWith(".mkv") -> "video/x-matroska"
            lower.endsWith(".mp4") || lower.endsWith(".m4v") -> "video/mp4"
            lower.endsWith(".webm") -> "video/webm"
            lower.endsWith(".avi") -> "video/x-msvideo"
            lower.endsWith(".ts") -> "video/mp2t"
            lower.endsWith(".srt") -> "application/x-subrip"
            lower.endsWith(".vtt") -> "text/vtt"
            lower.endsWith(".ass") || lower.endsWith(".ssa") -> "text/x-ssa"
            else -> "application/octet-stream"
        }
    }

    private class FtpConnection(host: String, port: Int) : AutoCloseable {
        private val control = Socket().apply {
            connect(InetSocketAddress(host, port), 5_000)
            soTimeout = 15_000
        }
        private val reader = BufferedReader(
            InputStreamReader(control.getInputStream(), StandardCharsets.UTF_8),
        )
        private val writer = BufferedWriter(
            OutputStreamWriter(control.getOutputStream(), StandardCharsets.UTF_8),
        )

        init {
            expect(220)
        }

        fun login(user: String, pass: String) {
            send("USER $user")
            val code = readCode()
            if (code == 331) {
                send("PASS $pass")
                expect(230)
            } else if (code != 230) {
                throw IOException("FTP USER rejected: $code")
            }
            send("OPTS UTF8 ON")
            readCode() // Optional on some servers
            send("TYPE I")
            expect(200)
        }

        fun size(remotePath: String): Long {
            send("SIZE $remotePath")
            val (code, msg) = readResponse()
            return if (code == 213) msg.trim().toLongOrNull() ?: -1L else -1L
        }

        fun openDataStream(remotePath: String, offset: Long): Socket {
            send("PASV")
            val (code, msg) = readResponse()
            if (code != 227) throw IOException("FTP PASV failed: $code $msg")
            val (dataHost, dataPort) = parsePasv(msg)
            val dataSocket = Socket().apply {
                connect(InetSocketAddress(dataHost, dataPort), 5_000)
                soTimeout = 30_000
            }
            try {
                if (offset > 0) {
                    send("REST $offset")
                    val restCode = readCode()
                    if (restCode != 350) {
                        throw IOException("FTP REST unsupported: $restCode")
                    }
                }
                send("RETR $remotePath")
                val retrCode = readCode()
                if (retrCode != 150 && retrCode != 125) {
                    throw IOException("FTP RETR failed: $retrCode")
                }
                return dataSocket
            } catch (e: IOException) {
                dataSocket.close()
                throw e
            }
        }

        private fun parsePasv(msg: String): Pair<String, Int> {
            val start = msg.indexOf('(')
            val end = msg.indexOf(')', start + 1)
            if (start < 0 || end < 0) throw IOException("Invalid PASV response: $msg")
            val nums = msg.substring(start + 1, end).split(',').mapNotNull { it.trim().toIntOrNull() }
            if (nums.size != 6) throw IOException("Invalid PASV tuple: $msg")
            val host = "${nums[0]}.${nums[1]}.${nums[2]}.${nums[3]}"
            val port = (nums[4] shl 8) + nums[5]
            return host to port
        }

        private fun send(cmd: String) {
            writer.write(cmd)
            writer.write("\r\n")
            writer.flush()
        }

        private fun expect(expected: Int) {
            val (code, msg) = readResponse()
            if (code != expected) {
                throw IOException("FTP expected $expected, got $code: $msg")
            }
        }

        private fun readCode(): Int = readResponse().first

        private fun readResponse(): Pair<Int, String> {
            val first = reader.readLine() ?: throw IOException("FTP EOF")
            if (first.length < 3) throw IOException("Malformed FTP line: $first")
            val code = first.substring(0, 3).toIntOrNull()
                ?: throw IOException("Malformed FTP code: $first")
            val text = StringBuilder(first.drop(4))
            if (first.length >= 4 && first[3] == '-') {
                val prefix = "$code "
                while (true) {
                    val line = reader.readLine() ?: break
                    text.append('\n').append(line)
                    if (line.startsWith(prefix)) break
                }
            }
            return code to text.toString()
        }

        override fun close() {
            try {
                send("QUIT")
            } catch (_: IOException) {
            }
            try {
                control.close()
            } catch (_: IOException) {
            }
        }
    }
}
