import std.env.*
import std.fs.*
import std.time.*

const CHUNK_SIZE: Int64 = 65536
const NUM_CHUNKS: Int64 = 1024
const TOTAL_BYTES: Int64 = CHUNK_SIZE * NUM_CHUNKS
const EXPECTED_CHECKSUM: Int64 = 8556445696

func sumBytes(data: Array<UInt8>, n: Int64): Int64 {
    var sum: Int64 = 0
    var i: Int64 = 0
    while (i < n) {
        sum += Int64(data[i])
        i += 1
    }
    return sum
}

func writeBenchFile(filePath: Path): (Int64, Int64) {
    let buf = Array<UInt8>(CHUNK_SIZE, repeat: 0u8)
    var baseSum: Int64 = 0
    var j: Int64 = 0
    while (j < CHUNK_SIZE) {
        let b = UInt8((j * 31 + 17) & 255)
        buf[j] = b
        baseSum += Int64(b)
        j += 1
    }
    let baseHead = Int64(buf[0]) + Int64(buf[1])

    var totalWritten: Int64 = 0
    var checksum: Int64 = 0
    try (f = File(filePath, Write)) {
        var c: Int64 = 0
        while (c < NUM_CHUNKS) {
            let b0 = UInt8(c & 255)
            let b1 = UInt8((c >> 8) & 255)
            buf[0] = b0
            buf[1] = b1
            f.write(buf)
            totalWritten += CHUNK_SIZE
            checksum += baseSum - baseHead + Int64(b0) + Int64(b1)
            c += 1
        }
    }
    return (totalWritten, checksum)
}

func readBenchFile(filePath: Path): (Int64, Int64) {
    let buf = Array<UInt8>(CHUNK_SIZE, repeat: 0u8)
    var totalRead: Int64 = 0
    var checksum: Int64 = 0
    try (f = File(filePath, Read)) {
        while (true) {
            let n = f.read(buf)
            if (n <= 0) {
                break
            }
            totalRead += n
            checksum += sumBytes(buf, n)
        }
    }
    return (totalRead, checksum)
}

main(): Int64 {
    let stamp = DateTime.now().toUnixTimeStamp().toNanoseconds()
    let filePath = getTempDirectory().join("cj_bench_file_io_${stamp}.bin")
    try {
        let tTotal0 = MonoTime.now()
        let tWrite0 = MonoTime.now()
        let (totalWritten, writeChecksum) = writeBenchFile(filePath)
        let writeMs = (MonoTime.now() - tWrite0).toMilliseconds()

        let tRead0 = MonoTime.now()
        let (totalRead, readChecksum) = readBenchFile(filePath)
        let readMs = (MonoTime.now() - tRead0).toMilliseconds()
        let elapsedMs = (MonoTime.now() - tTotal0).toMilliseconds()

        println("file_io bytes=${totalRead} write_ms=${writeMs} read_ms=${readMs} write_checksum=${writeChecksum} read_checksum=${readChecksum}")
        println("elapsed_ms=${elapsedMs}")
        if (totalWritten == TOTAL_BYTES && totalRead == TOTAL_BYTES &&
                writeChecksum == EXPECTED_CHECKSUM && readChecksum == writeChecksum) {
            return 0
        }
        return 1
    } finally {
        if (exists(filePath)) {
            remove(filePath)
        }
    }
}
