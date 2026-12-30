use std::fs::File;
use std::io::{Read, Write};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

const CHUNK_SIZE: usize = 65536;
const NUM_CHUNKS: usize = 1024;

fn sum_bytes(b: &[u8]) -> i64 {
    let mut s = 0i64;
    for &v in b {
        s += v as i64;
    }
    s
}

fn main() {
    let ts = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
    let fp = std::env::temp_dir().join(format!("rs_bench_file_io_{}.bin", ts));

    let t_tot = Instant::now();
    let tw = Instant::now();
    let mut buf = vec![0u8; CHUNK_SIZE];
    let mut base_sum = 0i64;
    for j in 0..CHUNK_SIZE {
        let b = ((j * 31 + 17) & 255) as u8;
        buf[j] = b;
        base_sum += b as i64;
    }
    let base_head = buf[0] as i64 + buf[1] as i64;
    let mut w_sum = 0i64;
    {
        let mut f = File::create(&fp).unwrap();
        for c in 0..NUM_CHUNKS {
            let b0 = (c & 255) as u8;
            let b1 = ((c >> 8) & 255) as u8;
            buf[0] = b0;
            buf[1] = b1;
            f.write_all(&buf).unwrap();
            w_sum += base_sum - base_head + b0 as i64 + b1 as i64;
        }
    }
    let write_ms = tw.elapsed().as_millis();

    let tr = Instant::now();
    let mut total_read = 0usize;
    let mut r_sum = 0i64;
    {
        let mut f = File::open(&fp).unwrap();
        let mut rbuf = vec![0u8; CHUNK_SIZE];
        loop {
            let n = f.read(&mut rbuf).unwrap();
            if n == 0 {
                break;
            }
            total_read += n;
            r_sum += sum_bytes(&rbuf[..n]);
        }
    }
    let read_ms = tr.elapsed().as_millis();
    let elapsed_ms = t_tot.elapsed().as_millis();
    let _ = std::fs::remove_file(&fp);
    println!(
        "file_io bytes={} write_ms={} read_ms={} write_checksum={} read_checksum={}\nelapsed_ms={}",
        total_read, write_ms, read_ms, w_sum, r_sum, elapsed_ms
    );
    if total_read != CHUNK_SIZE * NUM_CHUNKS || w_sum != 8556445696 || r_sum != w_sum {
        std::process::exit(1);
    }
}
