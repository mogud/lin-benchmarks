// HashMap<String, i64> & String Benchmark
// Exercises bulk insert/lookup, short-key lookup, integer-to-string formatting,
// short string concatenation, and String buffer building throughput.
use std::collections::HashMap;
use std::fmt::Write;
use std::time::Instant;

fn bench_map_bulk(n: i64, misses: i64) -> (i64, i64, u128) {
    let t0 = Instant::now();
    let mut m: HashMap<String, i64> = HashMap::new();
    for i in 0..n {
        let mut k = String::with_capacity(16);
        k.push_str("k_");
        let _ = write!(&mut k, "{}", i);
        m.insert(k, i * 3 + 1);
    }
    let mut sum: i64 = 0;
    let mut key_buf = String::with_capacity(16);
    for i in 0..n {
        key_buf.clear();
        key_buf.push_str("k_");
        let _ = write!(&mut key_buf, "{}", i);
        sum += m.get(&key_buf).copied().unwrap_or(0);
    }
    let mut miss_count: i64 = 0;
    for i in 0..misses {
        key_buf.clear();
        key_buf.push_str("m_");
        let _ = write!(&mut key_buf, "{}", i);
        if !m.contains_key(&key_buf) {
            miss_count += 1;
        }
    }
    (sum, miss_count, t0.elapsed().as_millis())
}

fn bench_short_key_lookup(iters: i64) -> (i64, u128) {
    let mut keys: Vec<String> = Vec::with_capacity(64);
    let mut m: HashMap<String, i64> = HashMap::with_capacity(128);
    for i in 0..64i64 {
        let k = format!("s{}", i);
        m.insert(k.clone(), i);
        keys.push(k);
    }
    let t0 = Instant::now();
    let mut sum: i64 = 0;
    for i in 0..iters {
        let k = &keys[(i & 63) as usize];
        sum += m.get(k).copied().unwrap_or(0);
    }
    (sum, t0.elapsed().as_millis())
}

fn bench_string_build(concat_iters: i64, sb_batches: i64) -> (i64, i64, u128) {
    let t0 = Instant::now();
    let mut concat_len: i64 = 0;
    for i in 0..concat_iters {
        let s = format!("id={}:ok", i);
        concat_len += s.len() as i64;
    }

    let mut sb_checksum: i64 = 0;
    for b in 0..sb_batches {
        let mut sb = String::with_capacity(1024);
        for j in 0..50i64 {
            let _ = write!(&mut sb, "k{}={};", j, j * 2 + b);
        }
        let bytes = sb.as_bytes();
        sb_checksum += bytes.len() as i64 + bytes[0] as i64 + bytes[bytes.len() - 1] as i64;
    }
    (concat_len, sb_checksum, t0.elapsed().as_millis())
}

fn main() {
    let t0 = Instant::now();
    let n_bulk: i64 = 200_000;
    let n_miss: i64 = 50_000;
    let n_short: i64 = 500_000;
    let n_concat: i64 = 100_000;
    let n_sb: i64 = 2_000;

    let (bulk_sum, miss_count, bulk_ms) = bench_map_bulk(n_bulk, n_miss);
    let (short_sum, short_ms) = bench_short_key_lookup(n_short);
    let (concat_len, sb_checksum, str_ms) = bench_string_build(n_concat, n_sb);
    let elapsed_ms = t0.elapsed().as_millis();

    let expected_bulk_sum: i64 = 59_999_900_000;
    let expected_short_sum: i64 = 15_749_488;
    let expected_concat_len: i64 = 1_088_890;
    let checksum =
        bulk_sum ^ (miss_count * 131) ^ (short_sum * 17) ^ (concat_len * 31) ^ sb_checksum;

    println!(
        "map_str bulk_ms={} short_ms={} str_ms={} checksum={}",
        bulk_ms, short_ms, str_ms, checksum
    );
    println!("elapsed_ms={}", elapsed_ms);

    if bulk_sum != expected_bulk_sum
        || miss_count != n_miss
        || short_sum != expected_short_sum
        || concat_len != expected_concat_len
        || sb_checksum <= 0
    {
        std::process::exit(1);
    }
}
