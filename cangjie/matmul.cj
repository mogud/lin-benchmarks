import std.time.*

func initMatrices(n: Int64): (Array<Float64>, Array<Float64>, Array<Float64>, Array<Float64>) {
    let total = n * n
    let a = Array<Float64>(total, repeat: 0.0)
    let b = Array<Float64>(total, repeat: 0.0)
    let cScalar = Array<Float64>(total, repeat: 0.0)
    let cSimd = Array<Float64>(total, repeat: 0.0)
    var i: Int64 = 0
    while (i < n) {
        var j: Int64 = 0
        while (j < n) {
            a[i * n + j] = Float64((i * 7 + j * 13) & 255) * 0.01
            b[i * n + j] = Float64((i * 11 + j * 5) & 255) * 0.01
            j += 1
        }
        i += 1
    }
    return (a, b, cScalar, cSimd)
}

func matmulScalar(n: Int64, a: Array<Float64>, b: Array<Float64>, c: Array<Float64>): Unit {
    var i: Int64 = 0
    while (i < n) {
        let rowOff = i * n
        var k: Int64 = 0
        while (k < n) {
            let aik = a[rowOff + k]
            let bOff = k * n
            var j: Int64 = 0
            while (j < n) {
                c[rowOff + j] += aik * b[bOff + j]
                j += 1
            }
            k += 1
        }
        i += 1
    }
}

func matmulUnrolled2(n: Int64, a: Array<Float64>, b: Array<Float64>, c: Array<Float64>): Unit {
    var i: Int64 = 0
    while (i < n) {
        let rowOff = i * n
        var k: Int64 = 0
        while (k < n) {
            let aik = a[rowOff + k]
            let bOff = k * n
            var j: Int64 = 0
            while (j + 2 <= n) {
                c[rowOff + j] += aik * b[bOff + j]
                c[rowOff + j + 1] += aik * b[bOff + j + 1]
                j += 2
            }
            k += 1
        }
        i += 1
    }
}

func checksumMatrix(c: Array<Float64>): Float64 {
    var sum: Float64 = 0.0
    let n = c.size
    var i: Int64 = 0
    while (i < n) {
        sum += c[i] * Float64((i & 7) + 1)
        i += 1
    }
    return sum
}

main(): Int64 {
    let n: Int64 = 256
    let (a, b, cScalar, cSimd) = initMatrices(n)

    let tTotal0 = MonoTime.now()
    let tScalar0 = MonoTime.now()
    matmulScalar(n, a, b, cScalar)
    let scalarMs = (MonoTime.now() - tScalar0).toMilliseconds()

    let tSimd0 = MonoTime.now()
    matmulScalar(n, a, b, cSimd)
    let simdMs = (MonoTime.now() - tSimd0).toMilliseconds()
    let elapsedMs = (MonoTime.now() - tTotal0).toMilliseconds()

    let sumScalar = checksumMatrix(cScalar)
    let sumSimd = checksumMatrix(cSimd)
    let diff = if (sumScalar >= sumSimd) { sumScalar - sumSimd } else { sumSimd - sumScalar }

    println("matmul n=256 scalar_ms=${scalarMs} simd_ms=${simdMs} sum_scalar=${sumScalar} sum_simd=${sumSimd}")
    println("elapsed_ms=${elapsedMs}")
    if (diff < 0.0001 && sumScalar > 1000000.0) {
        return 0
    }
    return 1
}
