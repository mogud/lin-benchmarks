// Multi-core Scheduler Contention Benchmark (Rust std::thread + std::sync::mpsc)
// Equivalent 3-phase workload to sched_contention.lin using pure std OS threads and channels:
//   1. Fan-out work-stealing style waves (128 waves x nProcs producers x 48 leaf tasks;
//      note: executed via std::thread::scope OS threads — pure std baseline without rayon/tokio).
//   2. Independent channel ping-pong (nProcs pairs x 24,000 rounds, bounded sync_channel(1)).
//   3. Yield storm (nProcs * 4 OS threads x 25,000 thread::yield_now() calls).
use std::sync::mpsc;
use std::thread;
use std::time::Instant;

fn bench_work_steal_fan_out(n_procs: i64, waves: i64, batch_per_proc: i64) -> i64 {
    let mut total: i64 = 0;
    for w in 0..waves {
        let wave_sum: i64 = thread::scope(|s| {
            let mut producers = Vec::with_capacity(n_procs as usize);
            for p in 0..n_procs {
                let base = w * 10_000 + p * batch_per_proc;
                producers.push(s.spawn(move || {
                    thread::scope(|ls| {
                        let mut leaves = Vec::with_capacity(batch_per_proc as usize);
                        for j in 0..batch_per_proc {
                            let seed = base + j;
                            leaves.push(ls.spawn(move || {
                                let mut x = seed
                                    .wrapping_mul(6364136223846793005i64)
                                    .wrapping_add(1442695040888963407i64);
                                x ^= x >> 17;
                                (x & 0xFFFF) + 1
                            }));
                        }
                        let mut sum: i64 = 0;
                        for lf in leaves {
                            sum += lf.join().unwrap();
                        }
                        sum
                    })
                }));
            }
            let mut sum: i64 = 0;
            for pr in producers {
                sum += pr.join().unwrap();
            }
            sum
        });
        total += wave_sum;
    }
    total
}

fn bench_independent_chan_ping_pong(n_pairs: i64, rounds: i64) -> i64 {
    thread::scope(|s| {
        let mut done_tasks = Vec::with_capacity(n_pairs as usize);
        for i in 0..n_pairs {
            let pair_id = i;
            let (req_tx, req_rx) = mpsc::sync_channel::<i64>(1);
            let (resp_tx, resp_rx) = mpsc::sync_channel::<i64>(1);
            let responder = s.spawn(move || {
                let mut acc: i64 = 0;
                for _ in 0..rounds {
                    match req_rx.recv() {
                        Ok(v) => {
                            acc += v;
                            let _ = resp_tx.send(v + 1);
                        }
                        Err(_) => break,
                    }
                }
                acc
            });
            done_tasks.push(s.spawn(move || {
                let mut sum: i64 = 0;
                for r in 0..rounds {
                    let _ = req_tx.send(pair_id + r);
                    match resp_rx.recv() {
                        Ok(v) => sum += v,
                        Err(_) => break,
                    }
                }
                drop(req_tx);
                drop(resp_rx);
                sum + responder.join().unwrap()
            }));
        }
        let mut total: i64 = 0;
        for dt in done_tasks {
            total += dt.join().unwrap();
        }
        total
    })
}

fn bench_yield_spawn_storm(n_workers: i64, yields_per_coro: i64) -> i64 {
    thread::scope(|s| {
        let mut tasks = Vec::with_capacity(n_workers as usize);
        for id in 0..n_workers {
            tasks.push(s.spawn(move || {
                let mut acc: i64 = 0;
                for k in 0..yields_per_coro {
                    thread::yield_now();
                    acc += (id + k) & 7;
                }
                acc
            }));
        }
        let mut total: i64 = 0;
        for t in tasks {
            total += t.join().unwrap();
        }
        total
    })
}

fn main() {
    let n_procs = thread::available_parallelism()
        .map(|n| n.get() as i64)
        .unwrap_or(1);
    let t_all = Instant::now();

    let t0 = Instant::now();
    let fan_sum = bench_work_steal_fan_out(n_procs, 128, 48);
    let fan_ms = t0.elapsed().as_millis();

    let t1 = Instant::now();
    let pp_sum = bench_independent_chan_ping_pong(n_procs, 24_000);
    let pp_ms = t1.elapsed().as_millis();

    let t2 = Instant::now();
    let yld_sum = bench_yield_spawn_storm(n_procs * 4, 25_000);
    let yld_ms = t2.elapsed().as_millis();

    let elapsed_ms = t_all.elapsed().as_millis();
    println!("procs={} worksteal_ms={} sum={}", n_procs, fan_ms, fan_sum);
    println!("procs={} chan_pingpong_ms={} sum={}", n_procs, pp_ms, pp_sum);
    println!("procs={} yield_storm_ms={} sum={}", n_procs, yld_ms, yld_sum);
    println!("elapsed_ms={}", elapsed_ms);

    let expected_pp = n_procs * (24_000 * 23_999 + 24_000) + n_procs * (n_procs - 1) * 24_000;
    let expected_yld = (n_procs * 4) * 25_000 * 7 / 2;
    if fan_sum <= 0 || pp_sum != expected_pp || yld_sum != expected_yld {
        std::process::exit(1);
    }
}
