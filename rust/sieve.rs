use std::time::Instant;

fn run_sieve(n: usize) -> (i64, i64) {
    let mut is_comp = vec![0u8; n + 1];
    let mut p = 2usize;
    while p * p <= n {
        if is_comp[p] == 0 {
            let mut j = p * p;
            while j <= n {
                is_comp[j] = 1;
                j += p;
            }
        }
        p += 1;
    }
    let mut count = 0i64;
    let mut sum = 0i64;
    for i in 2..=n {
        if is_comp[i] == 0 {
            count += 1;
            sum += i as i64;
        }
    }
    (count, sum)
}

fn main() {
    let t0 = Instant::now();
    let (count, sum) = run_sieve(2_000_000);
    let elapsed_ms = t0.elapsed().as_millis();
    println!("sieve n=2000000 primes={} sum={}\nelapsed_ms={}", count, sum, elapsed_ms);
    if count != 148933 || sum != 142913828922 {
        std::process::exit(1);
    }
}
