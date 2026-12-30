import std.time.*

func runSieve(n: Int64): (Int64, Int64) {
    let isComp = Array<UInt8>(n + 1, repeat: 0u8)
    var p: Int64 = 2
    while (p * p <= n) {
        if (isComp[p] == 0u8) {
            var j = p * p
            while (j <= n) {
                isComp[j] = 1u8
                j += p
            }
        }
        p += 1
    }
    var count: Int64 = 0
    var sum: Int64 = 0
    var i: Int64 = 2
    while (i <= n) {
        if (isComp[i] == 0u8) {
            count += 1
            sum += i
        }
        i += 1
    }
    return (count, sum)
}

main(): Int64 {
    let t0 = MonoTime.now()
    let (count, sum) = runSieve(2000000)
    let elapsedMs = (MonoTime.now() - t0).toMilliseconds()
    println("sieve n=2000000 primes=${count} sum=${sum}")
    println("elapsed_ms=${elapsedMs}")
    if (count == 148933 && sum == 142913828922) {
        return 0
    }
    return 1
}
