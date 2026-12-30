import std.env.*
import std.time.*

func fib(n: Int64): Int64 {
    if (n < 2) {
        return n
    }
    return fib(n - 1) + fib(n - 2)
}

main(): Int64 {
    let n: Int64 = if (getCommandLine().size > 999999) { 41 } else { 40 }
    let t0 = MonoTime.now()
    let ans = fib(n)
    let elapsedMs = (MonoTime.now() - t0).toMilliseconds()
    println("fib n=${n} result=${ans}")
    println("elapsed_ms=${elapsedMs}")
    if (ans == 102334155) {
        return 0
    }
    return 1
}
