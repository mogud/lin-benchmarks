use std::hint::black_box;
use std::time::Instant;

fn fib(n: i64) -> i64 {
    if n < 2 {
        return n;
    }
    fib(n - 1) + fib(n - 2)
}

fn main() {
    let n = black_box(40i64);
    let t0 = Instant::now();
    let ans = black_box(fib(n));
    let elapsed_ms = t0.elapsed().as_millis();
    println!("fib n={} result={}\nelapsed_ms={}", n, ans, elapsed_ms);
    if ans != 102334155 {
        std::process::exit(1);
    }
}
