// Cryptography Throughput Benchmark (RustCrypto: sha2 + aes-gcm + chacha20poly1305)
// Exercises SHA-256 32 MiB hashing, AES-128/256-GCM Seal/Open (32 MiB),
// and ChaCha20-Poly1305 Seal/Open (32 MiB).
use aes_gcm::aead::{AeadInPlace, KeyInit};
use aes_gcm::{Aes128Gcm, Aes256Gcm, Nonce as AesNonce};
use chacha20poly1305::{ChaCha20Poly1305, Nonce as ChaChaNonce};
use sha2::{Digest, Sha256};
use std::time::Instant;

fn make_pattern_bytes(n: usize) -> Vec<u8> {
    let mut buf = Vec::with_capacity(n);
    for i in 0..n {
        buf.push(((i * 131 + 17) & 0xFF) as u8);
    }
    buf
}

fn hex_encode(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);
    for &b in bytes {
        out.push(HEX[(b >> 4) as usize] as char);
        out.push(HEX[(b & 0x0f) as usize] as char);
    }
    out
}

fn bench_sha256(buf: &[u8]) -> (String, u128, f64) {
    let t0 = Instant::now();
    let digest = Sha256::digest(buf);
    let ns = t0.elapsed().as_nanos();
    let secs = if ns > 0 {
        ns as f64 / 1_000_000_000.0
    } else {
        0.000001
    };
    let mbps = buf.len() as f64 / (1024.0 * 1024.0) / secs;
    (hex_encode(&digest), ns / 1_000_000, mbps)
}

fn bench_aead<A: AeadInPlace>(
    aead: &A,
    nonce: &aes_gcm::aead::Nonce<A>,
    pt: &[u8],
    aad: &[u8],
    rounds: usize,
) -> (String, u128, u128, f64, f64, bool) {
    let mut sealed = Vec::with_capacity(pt.len() + 16);
    let mut opened = Vec::with_capacity(pt.len() + 16);

    let t_seal0 = Instant::now();
    for _ in 0..rounds {
        sealed.clear();
        sealed.extend_from_slice(pt);
        if aead.encrypt_in_place(nonce, aad, &mut sealed).is_err() {
            return (String::new(), 0, 0, 0.0, 0.0, false);
        }
    }
    let seal_ns = t_seal0.elapsed().as_nanos();

    let tag_hex = hex_encode(&sealed[pt.len()..pt.len() + 16]);

    let t_open0 = Instant::now();
    for _ in 0..rounds {
        opened.clear();
        opened.extend_from_slice(&sealed);
        if aead.decrypt_in_place(nonce, aad, &mut opened).is_err() {
            return (String::new(), 0, 0, 0.0, 0.0, false);
        }
    }
    let open_ns = t_open0.elapsed().as_nanos();

    let ok = opened.len() == pt.len()
        && opened[0] == pt[0]
        && opened[pt.len() - 1] == pt[pt.len() - 1];
    let total_bytes = (pt.len() * rounds) as f64;
    let seal_secs = if seal_ns > 0 {
        seal_ns as f64 / 1_000_000_000.0
    } else {
        0.000001
    };
    let open_secs = if open_ns > 0 {
        open_ns as f64 / 1_000_000_000.0
    } else {
        0.000001
    };
    let seal_mbps = total_bytes / (1024.0 * 1024.0) / seal_secs;
    let open_mbps = total_bytes / (1024.0 * 1024.0) / open_secs;
    (
        tag_hex,
        seal_ns / 1_000_000,
        open_ns / 1_000_000,
        seal_mbps,
        open_mbps,
        ok,
    )
}

fn main() {
    let sha_size = 32 * 1024 * 1024;
    let sha_buf = make_pattern_bytes(sha_size);

    let gcm_chunk_size = 64 * 1024;
    let gcm_rounds = 512;
    let gcm_pt = make_pattern_bytes(gcm_chunk_size);
    let aad = b"lin-crypto-bench-aad-v1";
    let nonce_bytes: [u8; 12] = [
        0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c,
    ];
    let key128: [u8; 16] = [
        0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e,
        0x1f,
    ];
    let key256: [u8; 32] = [
        0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e,
        0x2f, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x3b, 0x3c, 0x3d,
        0x3e, 0x3f,
    ];

    let gcm128 = Aes128Gcm::new_from_slice(&key128).unwrap();
    let gcm256 = Aes256Gcm::new_from_slice(&key256).unwrap();
    let chacha = ChaCha20Poly1305::new_from_slice(&key256).unwrap();
    let aes_nonce = AesNonce::from_slice(&nonce_bytes);
    let cc_nonce = ChaChaNonce::from_slice(&nonce_bytes);

    let t0 = Instant::now();
    let (sha_hex, sha_ms, sha_mbps) = bench_sha256(&sha_buf);
    let (tag128, seal128_ms, open128_ms, seal128_mbps, open128_mbps, ok128) =
        bench_aead(&gcm128, aes_nonce, &gcm_pt, aad, gcm_rounds);
    let (tag256, seal256_ms, open256_ms, seal256_mbps, open256_mbps, ok256) =
        bench_aead(&gcm256, aes_nonce, &gcm_pt, aad, gcm_rounds);
    let (tag_cc, seal_cc_ms, open_cc_ms, seal_cc_mbps, open_cc_mbps, ok_cc) =
        bench_aead(&chacha, cc_nonce, &gcm_pt, aad, gcm_rounds);
    let elapsed_ms = t0.elapsed().as_millis();

    println!(
        "sha256_32mib ms={} mbps={:.2} digest={}",
        sha_ms, sha_mbps, sha_hex
    );
    println!(
        "aes128_gcm_32mib seal_ms={} seal_mbps={:.2} open_ms={} open_mbps={:.2} tag={}",
        seal128_ms, seal128_mbps, open128_ms, open128_mbps, tag128
    );
    println!(
        "aes256_gcm_32mib seal_ms={} seal_mbps={:.2} open_ms={} open_mbps={:.2} tag={}",
        seal256_ms, seal256_mbps, open256_ms, open256_mbps, tag256
    );
    println!(
        "chacha20_poly1305_32mib seal_ms={} seal_mbps={:.2} open_ms={} open_mbps={:.2} tag={}",
        seal_cc_ms, seal_cc_mbps, open_cc_ms, open_cc_mbps, tag_cc
    );
    println!("elapsed_ms={}", elapsed_ms);

    let expected_sha = "245e4be432961dc68bda4234abed2f922aff97629469db646108ef964b651491";
    let expected_tag128 = "065f3b51cd8a0fd09d53b4221d93cbfa";
    let expected_tag256 = "c4a4d20dad9e18f2ab46e1ecd0742adc";
    let expected_tag_cc = "53293565f11fd3725d96832b2a9fcb88";
    if sha_hex != expected_sha
        || tag128 != expected_tag128
        || tag256 != expected_tag256
        || tag_cc != expected_tag_cc
        || !ok128
        || !ok256
        || !ok_cc
    {
        std::process::exit(1);
    }
}
