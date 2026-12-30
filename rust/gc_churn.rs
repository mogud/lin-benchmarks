use std::hint::black_box;
use std::time::Instant;

struct ChurnObj {
    id: i64,
    tag: i64,
    x: i64,
    y: i64,
}

fn run_churn(count: i64) -> i64 {
    let mut ring: Vec<Option<Box<ChurnObj>>> = (0..64).map(|_| None).collect();
    let mut checksum = 0i64;
    for i in 0..count {
        let obj = black_box(Box::new(ChurnObj {
            id: i,
            tag: (i & 255) + 1,
            x: (i * 7 + 13) & 1023,
            y: (i * 11 + 5) & 511,
        }));
        let slot = (i & 63) as usize;
        if let Some(prev) = ring[slot].as_ref() {
            checksum += prev.id + prev.tag + prev.x + prev.y;
        }
        ring[slot] = Some(obj);
    }
    for rem in ring.iter().flatten() {
        checksum += rem.id + rem.tag + rem.x + rem.y;
    }
    checksum
}

fn main() {
    let t0 = Instant::now();
    let checksum = run_churn(2_000_000);
    let elapsed_ms = t0.elapsed().as_millis();
    println!("gc_churn checksum={}\nelapsed_ms={}", checksum, elapsed_ms);
    if checksum != 2001789982848 {
        std::process::exit(1);
    }
}
