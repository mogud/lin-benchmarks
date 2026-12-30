use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::thread;
use std::time::Instant;

const MESSAGES: usize = 20000;
const MSG_SIZE: usize = 1024;

fn sum_bytes(b: &[u8]) -> i64 {
    let mut s = 0i64;
    for &v in b {
        s += v as i64;
    }
    s
}

fn main() {
    let ln = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = ln.local_addr().unwrap();
    let handle = thread::spawn(move || {
        let (mut conn, _) = ln.accept().unwrap();
        let _ = conn.set_nodelay(true);
        let mut buf = vec![0u8; 4096];
        let mut echoed = 0i64;
        loop {
            let n = conn.read(&mut buf).unwrap();
            if n == 0 {
                break;
            }
            conn.write_all(&buf[..n]).unwrap();
            echoed += n as i64;
        }
        echoed
    });

    let mut client = TcpStream::connect(addr).unwrap();
    let _ = client.set_nodelay(true);
    let mut send_buf = vec![0u8; MSG_SIZE];
    let mut base_sum = 0i64;
    for j in 0..MSG_SIZE {
        let b = ((j * 13 + 7) & 255) as u8;
        send_buf[j] = b;
        base_sum += b as i64;
    }
    let base_head = send_buf[0] as i64 + send_buf[1] as i64;
    let mut recv_buf = vec![0u8; MSG_SIZE];

    let t0 = Instant::now();
    let mut total_bytes = 0i64;
    let mut send_sum = 0i64;
    let mut recv_sum = 0i64;
    for i in 0..MESSAGES {
        let b0 = (i & 255) as u8;
        let b1 = ((i >> 8) & 255) as u8;
        send_buf[0] = b0;
        send_buf[1] = b1;
        send_sum += base_sum - base_head + b0 as i64 + b1 as i64;
        client.write_all(&send_buf).unwrap();
        client.read_exact(&mut recv_buf).unwrap();
        if recv_buf[0] != b0 || recv_buf[1] != b1 {
            std::process::exit(1);
        }
        total_bytes += recv_buf.len() as i64;
        recv_sum += sum_bytes(&recv_buf);
    }
    let elapsed_ms = t0.elapsed().as_millis();
    drop(client);
    let srv_bytes = handle.join().unwrap();
    println!(
        "tcp_echo total_bytes={} server_bytes={} checksum={}\nelapsed_ms={}",
        total_bytes, srv_bytes, recv_sum, elapsed_ms
    );
    if total_bytes != (MESSAGES * MSG_SIZE) as i64
        || srv_bytes != (MESSAGES * MSG_SIZE) as i64
        || send_sum != 2613977680
        || recv_sum != 2613977680
    {
        std::process::exit(1);
    }
}
