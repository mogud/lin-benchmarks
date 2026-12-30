// Multi-core M:N Scheduler Contention Benchmark
// 1:1 equivalent to lin/sched_contention.lin using Cangjie lightweight spawn,
// ArrayBlockingQueue(1), and sleep(Duration.Zero) cooperative yield.
import std.collection.*
import std.collection.concurrent.*
import std.runtime.*
import std.time.*

@OverflowWrapping
func mixSeed(seed: Int64): Int64 {
    var x = seed * 6364136223846793005 + 1442695040888963407
    x = x ^ (x >> 17)
    return (x & 0xFFFF) + 1
}

func benchWorkStealFanOut(nProcs: Int64, waves: Int64, batchPerProc: Int64): Int64 {
    var total: Int64 = 0
    var w: Int64 = 0
    while (w < waves) {
        let producers = ArrayList<Future<Int64>>(nProcs)
        var p: Int64 = 0
        while (p < nProcs) {
            let base = w * 10000 + p * batchPerProc
            producers.add(spawn { =>
                let leaves = ArrayList<Future<Int64>>(batchPerProc)
                var j: Int64 = 0
                while (j < batchPerProc) {
                    let seed = base + j
                    leaves.add(spawn { =>
                        mixSeed(seed)
                    })
                    j += 1
                }
                var sum: Int64 = 0
                for (lf in leaves) {
                    sum += lf.get()
                }
                sum
            })
            p += 1
        }
        for (pr in producers) {
            total += pr.get()
        }
        w += 1
    }
    return total
}

func benchIndependentChanPingPong(nPairs: Int64, rounds: Int64): Int64 {
    let doneTasks = ArrayList<Future<Int64>>(nPairs)
    var i: Int64 = 0
    while (i < nPairs) {
        let pairId = i
        let req = ArrayBlockingQueue<Int64>(1)
        let resp = ArrayBlockingQueue<Int64>(1)
        let responder = spawn { =>
            var acc: Int64 = 0
            var r: Int64 = 0
            while (r < rounds) {
                let v = req.remove()
                acc += v
                resp.add(v + 1)
                r += 1
            }
            acc
        }
        doneTasks.add(spawn { =>
            var sum: Int64 = 0
            var r: Int64 = 0
            while (r < rounds) {
                req.add(pairId + r)
                let v = resp.remove()
                sum += v
                r += 1
            }
            let rSum = responder.get()
            sum + rSum
        })
        i += 1
    }
    var total: Int64 = 0
    for (dt in doneTasks) {
        total += dt.get()
    }
    return total
}

func benchYieldSpawnStorm(nWorkers: Int64, yieldsPerCoro: Int64): Int64 {
    let tasks = ArrayList<Future<Int64>>(nWorkers)
    var i: Int64 = 0
    while (i < nWorkers) {
        let id = i
        tasks.add(spawn { =>
            var acc: Int64 = 0
            var k: Int64 = 0
            while (k < yieldsPerCoro) {
                sleep(Duration.Zero)
                acc += (id + k) & 7
                k += 1
            }
            acc
        })
        i += 1
    }
    var total: Int64 = 0
    for (t in tasks) {
        total += t.get()
    }
    return total
}

main(): Int64 {
    let nProcs = getProcessorCount()
    let tAll = MonoTime.now()

    let t0 = MonoTime.now()
    let fanSum = benchWorkStealFanOut(nProcs, 128, 48)
    let fanMs = (MonoTime.now() - t0).toMilliseconds()

    let t1 = MonoTime.now()
    let ppSum = benchIndependentChanPingPong(nProcs, 24000)
    let ppMs = (MonoTime.now() - t1).toMilliseconds()

    let t2 = MonoTime.now()
    let yldSum = benchYieldSpawnStorm(nProcs * 4, 25000)
    let yldMs = (MonoTime.now() - t2).toMilliseconds()

    let elapsedMs = (MonoTime.now() - tAll).toMilliseconds()
    println("procs=${nProcs} worksteal_ms=${fanMs} sum=${fanSum}")
    println("procs=${nProcs} chan_pingpong_ms=${ppMs} sum=${ppSum}")
    println("procs=${nProcs} yield_storm_ms=${yldMs} sum=${yldSum}")
    println("elapsed_ms=${elapsedMs}")
    return 0
}
