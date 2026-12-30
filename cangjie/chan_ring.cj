// M:N Coroutine + Channel Token Ring Benchmark
// 100 coroutines in a ring passing a token 100,000 hops (1,000 full laps).
// 1:1 equivalent to lin/chan_ring.lin using Cangjie lightweight spawn + ArrayBlockingQueue(1).
import std.collection.*
import std.collection.concurrent.*
import std.time.*

main(): Int64 {
    let t0 = MonoTime.now()
    let nNodes: Int64 = 100
    let hops: Int64 = 100000

    let chs = Array<ArrayBlockingQueue<Int64>>(nNodes) { _ =>
        ArrayBlockingQueue<Int64>(1)
    }
    let done = ArrayBlockingQueue<Int64>(1)
    let futs = ArrayList<Future<Int64>>(nNodes)

    var i: Int64 = 0
    while (i < nNodes) {
        let cur = chs[i]
        let next = chs[(i + 1) % nNodes]
        futs.add(spawn { =>
            while (true) {
                let v = cur.remove()
                if (v < 0) {
                    next.add(-1)
                    return 0
                }
                if (v == 0) {
                    done.add(0)
                    next.add(-1)
                    return 0
                }
                next.add(v - 1)
            }
            0
        })
        i += 1
    }

    chs[0].add(hops)
    let fin = done.remove()
    for (f in futs) {
        f.get()
    }

    let elapsedNs = (MonoTime.now() - t0).toNanoseconds()
    let elapsedMs = elapsedNs / 1000000
    let elapsedUs = elapsedNs / 1000
    println("ring nodes=${nNodes} hops=${hops} final=${fin}")
    println("elapsed_ms=${elapsedMs} elapsed_us=${elapsedUs}")
    if (fin == 0) {
        return 0
    }
    return 1
}
