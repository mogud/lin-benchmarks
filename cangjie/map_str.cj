// HashMap<String, Int64> & String Benchmark
// 1:1 equivalent to lin/map_str.lin.
import std.collection.*
import std.time.*

func benchMapBulk(n: Int64, misses: Int64): (Int64, Int64, Int64) {
    let t0 = MonoTime.now()
    let m = HashMap<String, Int64>()
    var i: Int64 = 0
    while (i < n) {
        let k = "k_${i}"
        m.add(k, i * 3 + 1)
        i += 1
    }
    var sum: Int64 = 0
    i = 0
    while (i < n) {
        let k = "k_${i}"
        sum += m.get(k) ?? 0
        i += 1
    }
    var missCount: Int64 = 0
    i = 0
    while (i < misses) {
        let k = "m_${i}"
        if (!m.contains(k)) {
            missCount += 1
        }
        i += 1
    }
    let ms = (MonoTime.now() - t0).toMilliseconds()
    return (sum, missCount, ms)
}

func benchShortKeyLookup(iters: Int64): (Int64, Int64) {
    let keys = Array<String>(64, repeat: "")
    let m = HashMap<String, Int64>(128)
    var i: Int64 = 0
    while (i < 64) {
        let k = "s${i}"
        keys[i] = k
        m.add(k, i)
        i += 1
    }
    let t0 = MonoTime.now()
    var sum: Int64 = 0
    i = 0
    while (i < iters) {
        let k = keys[i & 63]
        sum += m.get(k) ?? 0
        i += 1
    }
    let ms = (MonoTime.now() - t0).toMilliseconds()
    return (sum, ms)
}

func benchStringBuild(concatIters: Int64, sbBatches: Int64): (Int64, Int64, Int64) {
    let t0 = MonoTime.now()
    var concatLen: Int64 = 0
    var i: Int64 = 0
    while (i < concatIters) {
        let s = "id=${i}:ok"
        concatLen += s.size
        i += 1
    }

    var sbChecksum: Int64 = 0
    var b: Int64 = 0
    while (b < sbBatches) {
        let sb = StringBuilder(1024)
        var j: Int64 = 0
        while (j < 50) {
            sb.append("k")
            sb.append(j)
            sb.append("=")
            sb.append(j * 2 + b)
            sb.append(";")
            j += 1
        }
        let built = sb.toString()
        sbChecksum += built.size + Int64(built[0]) + Int64(built[built.size - 1])
        b += 1
    }
    let ms = (MonoTime.now() - t0).toMilliseconds()
    return (concatLen, sbChecksum, ms)
}

main(): Int64 {
    let t0 = MonoTime.now()
    let nBulk: Int64 = 200000
    let nMiss: Int64 = 50000
    let nShort: Int64 = 500000
    let nConcat: Int64 = 100000
    let nSb: Int64 = 2000

    let (bulkSum, missCount, bulkMs) = benchMapBulk(nBulk, nMiss)
    let (shortSum, shortMs) = benchShortKeyLookup(nShort)
    let (concatLen, sbChecksum, strMs) = benchStringBuild(nConcat, nSb)
    let elapsedMs = (MonoTime.now() - t0).toMilliseconds()

    let expectedBulkSum: Int64 = 59999900000
    let expectedShortSum: Int64 = 15749488
    let expectedConcatLen: Int64 = 1088890
    let checksum = bulkSum ^ (missCount * 131) ^ (shortSum * 17) ^ (concatLen * 31) ^ sbChecksum

    println("map_str bulk_ms=${bulkMs} short_ms=${shortMs} str_ms=${strMs} checksum=${checksum}")
    println("elapsed_ms=${elapsedMs}")

    if (bulkSum == expectedBulkSum && missCount == nMiss && shortSum == expectedShortSum &&
            concatLen == expectedConcatLen && sbChecksum > 0) {
        return 0
    }
    return 1
}
