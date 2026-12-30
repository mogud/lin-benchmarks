// Thread + Channel Token Ring Benchmark (Rust std::thread + std::sync::mpsc::sync_channel)
// 100 threads in a ring passing a token 100,000 hops (1,000 full laps).
use std::sync::mpsc;
use std::thread;
use std::time::Instant;

fn main() {
    let t0 = Instant::now();
    let n_nodes: usize = 100;
    let hops: i64 = 100_000;

    let mut senders = Vec::with_capacity(n_nodes);
    let mut receivers = Vec::with_capacity(n_nodes);
    for _ in 0..n_nodes {
        let (tx, rx) = mpsc::sync_channel::<i64>(1);
        senders.push(tx);
        receivers.push(rx);
    }

    let (done_tx, done_rx) = mpsc::sync_channel::<i64>(1);
    let first_tx = senders[0].clone();

    let mut handles = Vec::with_capacity(n_nodes);
    for i in 0..n_nodes {
        let rx = receivers.remove(0);
        let next_tx = senders[(i + 1) % n_nodes].clone();
        let dtx = done_tx.clone();
        handles.push(thread::spawn(move || {
            while let Ok(v) = rx.recv() {
                if v <= 0 {
                    let _ = dtx.send(0);
                    break;
                }
                if next_tx.send(v - 1).is_err() {
                    break;
                }
            }
        }));
    }
    drop(done_tx);

    let _ = first_tx.send(hops);
    let fin = done_rx.recv().unwrap_or(-1);
    drop(first_tx);
    drop(senders);
    for h in handles {
        let _ = h.join();
    }

    let elapsed_ms = t0.elapsed().as_millis();
    println!("ring nodes={} hops={} final={}", n_nodes, hops, fin);
    println!("elapsed_ms={}", elapsed_ms);
    if fin != 0 {
        std::process::exit(1);
    }
}
