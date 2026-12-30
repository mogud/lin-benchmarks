import std.net.*
import std.time.*

const MESSAGES: Int64 = 20000
const MSG_SIZE: Int64 = 1024
const TOTAL_BYTES: Int64 = MESSAGES * MSG_SIZE
const EXPECTED_CHECKSUM: Int64 = 2613977680

func sumBytes(data: Array<UInt8>, n: Int64): Int64 {
    var sum: Int64 = 0
    var i: Int64 = 0
    while (i < n) {
        sum += Int64(data[i])
        i += 1
    }
    return sum
}

func readExact(sock: TcpSocket, buf: Array<UInt8>): Bool {
    var off: Int64 = 0
    let target = buf.size
    while (off < target) {
        let n = sock.read(buf[off..target])
        if (n <= 0) {
            return false
        }
        off += n
    }
    return true
}

func runEchoServer(server: TcpServerSocket): Int64 {
    var echoed: Int64 = 0
    try (conn = server.accept()) {
        conn.noDelay = true
        let buf = Array<UInt8>(4096, repeat: 0u8)
        while (true) {
            let n = conn.read(buf)
            if (n <= 0) {
                break
            }
            conn.write(buf[0..n])
            echoed += n
        }
    }
    return echoed
}

main(): Int64 {
    var ok = false
    try (server = TcpServerSocket(bindAt: IPSocketAddress("127.0.0.1", 0u16))) {
        server.bind()
        let port = (server.localAddress as IPSocketAddress).getOrThrow().port
        let serverFut = spawn { => runEchoServer(server) }

        let sendBuf = Array<UInt8>(MSG_SIZE, repeat: 0u8)
        var baseSum: Int64 = 0
        var j: Int64 = 0
        while (j < MSG_SIZE) {
            let b = UInt8((j * 13 + 7) & 255)
            sendBuf[j] = b
            baseSum += Int64(b)
            j += 1
        }
        let baseHead = Int64(sendBuf[0]) + Int64(sendBuf[1])
        let recvBuf = Array<UInt8>(MSG_SIZE, repeat: 0u8)

        var totalBytes: Int64 = 0
        var sendSum: Int64 = 0
        var recvSum: Int64 = 0
        var headerErrors: Int64 = 0
        var elapsedNs: Int64 = 0

        try (client = TcpSocket("127.0.0.1", port)) {
            client.connect()
            client.noDelay = true

            let t0 = MonoTime.now()
            var i: Int64 = 0
            while (i < MESSAGES) {
                let b0 = UInt8(i & 255)
                let b1 = UInt8((i >> 8) & 255)
                sendBuf[0] = b0
                sendBuf[1] = b1
                sendSum += baseSum - baseHead + Int64(b0) + Int64(b1)

                client.write(sendBuf)
                if (!readExact(client, recvBuf)) {
                    println("tcp_echo read_error at i=${i}")
                    return 1
                }
                if (recvBuf[0] != b0 || recvBuf[1] != b1) {
                    headerErrors += 1
                }
                totalBytes += MSG_SIZE
                recvSum += sumBytes(recvBuf, MSG_SIZE)
                i += 1
            }
            elapsedNs = (MonoTime.now() - t0).toNanoseconds()
        }

        let serverBytes = serverFut.get()
        let elapsedMs = elapsedNs / 1000000
        let msgPerSec: Int64 = if (elapsedNs > 0) { MESSAGES * 1000000000 / elapsedNs } else { 0 }

        println("tcp_echo messages=${MESSAGES} msg_bytes=${MSG_SIZE} total_bytes=${totalBytes} server_bytes=${serverBytes} checksum=${recvSum} msg_per_sec=${msgPerSec}")
        println("elapsed_ms=${elapsedMs}")
        if (totalBytes == TOTAL_BYTES && serverBytes == TOTAL_BYTES &&
                sendSum == EXPECTED_CHECKSUM && recvSum == EXPECTED_CHECKSUM && headerErrors == 0) {
            ok = true
        }
    }
    if (ok) {
        return 0
    }
    return 1
}
