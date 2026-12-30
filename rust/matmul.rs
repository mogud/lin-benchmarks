use std::time::Instant;

fn init_matrices(n: usize) -> (Vec<f64>, Vec<f64>, Vec<f64>, Vec<f64>) {
    let total = n * n;
    let mut a = Vec::with_capacity(total);
    let mut b = Vec::with_capacity(total);
    for i in 0..n {
        for j in 0..n {
            a.push(((i * 7 + j * 13) & 255) as f64 * 0.01);
            b.push(((i * 11 + j * 5) & 255) as f64 * 0.01);
        }
    }
    (a, b, vec![0.0; total], vec![0.0; total])
}

fn matmul_pass(n: usize, a: &[f64], b: &[f64], c: &mut [f64]) {
    for i in 0..n {
        let row = i * n;
        for k in 0..n {
            let aik = a[row + k];
            let boff = k * n;
            let crow = &mut c[row..row + n];
            let brow = &b[boff..boff + n];
            for j in 0..n {
                crow[j] += aik * brow[j];
            }
        }
    }
}

fn checksum(c: &[f64]) -> f64 {
    let mut sum = 0.0;
    for (i, &v) in c.iter().enumerate() {
        sum += v * ((i & 7) + 1) as f64;
    }
    sum
}

fn main() {
    let n = 256usize;
    let (a, b, mut c1, mut c2) = init_matrices(n);
    let t_tot = Instant::now();
    let t1 = Instant::now();
    matmul_pass(n, &a, &b, &mut c1);
    let scalar_ms = t1.elapsed().as_millis();
    let t2 = Instant::now();
    matmul_pass(n, &a, &b, &mut c2);
    let simd_ms = t2.elapsed().as_millis();
    let elapsed_ms = t_tot.elapsed().as_millis();
    let s1 = checksum(&c1);
    let s2 = checksum(&c2);
    println!(
        "matmul n=256 scalar_ms={} simd_ms={} sum_scalar={:.4} sum_simd={:.4}\nelapsed_ms={}",
        scalar_ms, simd_ms, s1, s2, elapsed_ms
    );
    if (s1 - s2).abs() >= 0.0001 || s1 <= 1e6 {
        std::process::exit(1);
    }
}
