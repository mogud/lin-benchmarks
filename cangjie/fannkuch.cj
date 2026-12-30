// Benchmarks Game: fannkuch-redux (N = 10)
// 1:1 equivalent to lin/fannkuch.lin.
import std.time.*

func fannkuch(n: Int64): (Int64, Int64) {
    let perm = Array<Int64>(16, repeat: 0)
    let perm1 = Array<Int64>(16, repeat: 0)
    let count = Array<Int64>(16, repeat: 0)
    var i: Int64 = 0
    while (i < n) {
        perm1[i] = i
        i += 1
    }
    var maxFlips: Int64 = 0
    var checksum: Int64 = 0
    var permCount: Int64 = 0
    var r: Int64 = n

    while (true) {
        while (r != 1) {
            count[r - 1] = r
            r -= 1
        }
        i = 0
        while (i < n) {
            perm[i] = perm1[i]
            i += 1
        }
        var flips: Int64 = 0
        var k = perm[0]
        while (k != 0) {
            let k2 = (k + 1) >> 1
            i = 0
            while (i < k2) {
                let tmp = perm[i]
                perm[i] = perm[k - i]
                perm[k - i] = tmp
                i += 1
            }
            flips += 1
            k = perm[0]
        }
        if (flips > maxFlips) {
            maxFlips = flips
        }
        if ((permCount & 1) == 0) {
            checksum += flips
        } else {
            checksum -= flips
        }

        while (true) {
            if (r == n) {
                return (checksum, maxFlips)
            }
            let perm0 = perm1[0]
            i = 0
            while (i < r) {
                perm1[i] = perm1[i + 1]
                i += 1
            }
            perm1[r] = perm0
            count[r] -= 1
            if (count[r] > 0) {
                break
            }
            r += 1
        }
        permCount += 1
    }
    return (checksum, maxFlips)
}

main(): Int64 {
    let t0 = MonoTime.now()
    let (checksum, maxFlips) = fannkuch(10)
    let elapsedMs = (MonoTime.now() - t0).toMilliseconds()
    println("checksum=${checksum} max_flips=${maxFlips}")
    println("elapsed_ms=${elapsedMs}")
    if (checksum == 73196 && maxFlips == 38) {
        return 0
    }
    return 1
}
