// Benchmarks Game: fannkuch-redux (N = 10)
// Exercises tight integer loops, array indexing, and branch codegen.
use std::hint::black_box;
use std::time::Instant;

fn fannkuch(n: usize) -> (i64, i64) {
    let mut perm = [0usize; 16];
    let mut perm1 = [0usize; 16];
    let mut count = [0usize; 16];
    for i in 0..n {
        perm1[i] = i;
    }
    let mut max_flips: i64 = 0;
    let mut checksum: i64 = 0;
    let mut perm_count: i64 = 0;
    let mut r = n;

    loop {
        while r != 1 {
            count[r - 1] = r;
            r -= 1;
        }
        perm[..n].copy_from_slice(&perm1[..n]);
        let mut flips: i64 = 0;
        let mut k = perm[0];
        while k != 0 {
            let k2 = (k + 1) >> 1;
            for i in 0..k2 {
                perm.swap(i, k - i);
            }
            flips += 1;
            k = perm[0];
        }
        if flips > max_flips {
            max_flips = flips;
        }
        if (perm_count & 1) == 0 {
            checksum += flips;
        } else {
            checksum -= flips;
        }

        loop {
            if r == n {
                return (checksum, max_flips);
            }
            let perm0 = perm1[0];
            for i in 0..r {
                perm1[i] = perm1[i + 1];
            }
            perm1[r] = perm0;
            count[r] -= 1;
            if count[r] > 0 {
                break;
            }
            r += 1;
        }
        perm_count += 1;
    }
}

fn main() {
    let t0 = Instant::now();
    let (checksum, max_flips) = fannkuch(black_box(10));
    let elapsed_ms = t0.elapsed().as_millis();
    println!("checksum={} max_flips={}", checksum, max_flips);
    println!("elapsed_ms={}", elapsed_ms);
    if checksum != 73196 || max_flips != 38 {
        std::process::exit(1);
    }
}
