import std.time.*

const CHURN_COUNT: Int64 = 2000000
const RING_SIZE: Int64 = 64
const EXPECTED_CHECKSUM: Int64 = 2001789982848

class ChurnObj {
    let id: Int64
    let tag: Int64
    let x: Int64
    let y: Int64

    init(id: Int64, tag: Int64, x: Int64, y: Int64) {
        this.id = id
        this.tag = tag
        this.x = x
        this.y = y
    }
}

func runChurn(count: Int64): Int64 {
    let ring = Array<?ChurnObj>(RING_SIZE, repeat: None)
    var checksum: Int64 = 0
    var i: Int64 = 0
    while (i < count) {
        let obj = ChurnObj(
            i,
            (i & 255) + 1,
            (i * 7 + 13) & 1023,
            (i * 11 + 5) & 511
        )
        let slot = i & 63
        if (let Some(prev) <- ring[slot]) {
            checksum += prev.id + prev.tag + prev.x + prev.y
        }
        ring[slot] = Some(obj)
        i += 1
    }
    var s: Int64 = 0
    while (s < RING_SIZE) {
        if (let Some(rem) <- ring[s]) {
            checksum += rem.id + rem.tag + rem.x + rem.y
        }
        s += 1
    }
    return checksum
}

main(): Int64 {
    let t0 = MonoTime.now()
    let checksum = runChurn(CHURN_COUNT)
    let elapsedMs = (MonoTime.now() - t0).toMilliseconds()
    println("gc_churn count=${CHURN_COUNT} ring=${RING_SIZE} checksum=${checksum}")
    println("elapsed_ms=${elapsedMs}")
    if (checksum == EXPECTED_CHECKSUM) {
        return 0
    }
    return 1
}
