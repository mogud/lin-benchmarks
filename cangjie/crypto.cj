// Cryptography Throughput Benchmark
// 1:1 equivalent to lin/crypto.lin: 32 MiB SHA-256 + 32 MiB AES-128/256-GCM Seal/Open
// + 32 MiB ChaCha20-Poly1305 Seal/Open.
// Note: Cangjie 1.2.1 base SDK (`std.crypto.{digest, cipher}`) only provides abstract
// interfaces (`Digest`, `BlockCipher`) without bundling `stdx.crypto.*` concrete algorithms,
// so this benchmark implements pure-Cangjie FIPS 180-4 SHA-256, NIST SP 800-38D AES-GCM
// (with 4-table AES T-tables + 4-bit Shoup GHASH), and RFC 8439 ChaCha20-Poly1305.
import std.time.*

func makePatternBytes(n: Int64): Array<UInt8> {
    let buf = Array<UInt8>(n, repeat: 0u8)
    var i: Int64 = 0
    while (i < n) {
        buf[i] = UInt8((i * 131 + 17) & 0xFF)
        i += 1
    }
    return buf
}

func hexEncode(data: Array<UInt8>, off: Int64, len: Int64): String {
    let digits = "0123456789abcdef".toArray()
    let out = Array<UInt8>(len * 2, repeat: 0u8)
    var i: Int64 = 0
    while (i < len) {
        let b = Int64(data[off + i])
        out[i * 2] = digits[b >> 4]
        out[i * 2 + 1] = digits[b & 15]
        i += 1
    }
    return String.fromUtf8(out)
}

@OverflowWrapping
func rotr32(x: UInt32, n: Int64): UInt32 {
    return (x >> n) | (x << (32 - n))
}

@OverflowWrapping
func rotl32(x: UInt32, n: Int64): UInt32 {
    return (x << n) | (x >> (32 - n))
}

@OverflowWrapping
func loadBE32(b: Array<UInt8>, off: Int64): UInt32 {
    return (UInt32(b[off]) << 24) |
        (UInt32(b[off + 1]) << 16) |
        (UInt32(b[off + 2]) << 8) |
        UInt32(b[off + 3])
}

@OverflowWrapping
func storeBE32(b: Array<UInt8>, off: Int64, v: UInt32): Unit {
    b[off] = UInt8((v >> 24) & 0xFFu32)
    b[off + 1] = UInt8((v >> 16) & 0xFFu32)
    b[off + 2] = UInt8((v >> 8) & 0xFFu32)
    b[off + 3] = UInt8(v & 0xFFu32)
}

@OverflowWrapping
func loadBE64(b: Array<UInt8>, off: Int64): UInt64 {
    return (UInt64(loadBE32(b, off)) << 32) | UInt64(loadBE32(b, off + 4))
}

@OverflowWrapping
func storeBE64(b: Array<UInt8>, off: Int64, v: UInt64): Unit {
    storeBE32(b, off, UInt32((v >> 32) & 0xFFFFFFFFu64))
    storeBE32(b, off + 4, UInt32(v & 0xFFFFFFFFu64))
}

@OverflowWrapping
func loadLE32(b: Array<UInt8>, off: Int64): UInt32 {
    return UInt32(b[off]) |
        (UInt32(b[off + 1]) << 8) |
        (UInt32(b[off + 2]) << 16) |
        (UInt32(b[off + 3]) << 24)
}

@OverflowWrapping
func storeLE32(b: Array<UInt8>, off: Int64, v: UInt32): Unit {
    b[off] = UInt8(v & 0xFFu32)
    b[off + 1] = UInt8((v >> 8) & 0xFFu32)
    b[off + 2] = UInt8((v >> 16) & 0xFFu32)
    b[off + 3] = UInt8((v >> 24) & 0xFFu32)
}

@OverflowWrapping
func storeLE64(b: Array<UInt8>, off: Int64, v: UInt64): Unit {
    storeLE32(b, off, UInt32(v & 0xFFFFFFFFu64))
    storeLE32(b, off + 4, UInt32((v >> 32) & 0xFFFFFFFFu64))
}

// ---------- FIPS 180-4 SHA-256 ----------

let SHA256_K: Array<UInt32> = [
    0x428a2f98u32, 0x71374491u32, 0xb5c0fbcfu32, 0xe9b5dba5u32,
    0x3956c25bu32, 0x59f111f1u32, 0x923f82a4u32, 0xab1c5ed5u32,
    0xd807aa98u32, 0x12835b01u32, 0x243185beu32, 0x550c7dc3u32,
    0x72be5d74u32, 0x80deb1feu32, 0x9bdc06a7u32, 0xc19bf174u32,
    0xe49b69c1u32, 0xefbe4786u32, 0x0fc19dc6u32, 0x240ca1ccu32,
    0x2de92c6fu32, 0x4a7484aau32, 0x5cb0a9dcu32, 0x76f988dau32,
    0x983e5152u32, 0xa831c66du32, 0xb00327c8u32, 0xbf597fc7u32,
    0xc6e00bf3u32, 0xd5a79147u32, 0x06ca6351u32, 0x14292967u32,
    0x27b70a85u32, 0x2e1b2138u32, 0x4d2c6dfcu32, 0x53380d13u32,
    0x650a7354u32, 0x766a0abbu32, 0x81c2c92eu32, 0x92722c85u32,
    0xa2bfe8a1u32, 0xa81a664bu32, 0xc24b8b70u32, 0xc76c51a3u32,
    0xd192e819u32, 0xd6990624u32, 0xf40e3585u32, 0x106aa070u32,
    0x19a4c116u32, 0x1e376c08u32, 0x2748774cu32, 0x34b0bcb5u32,
    0x391c0cb3u32, 0x4ed8aa4au32, 0x5b9cca4fu32, 0x682e6ff3u32,
    0x748f82eeu32, 0x78a5636fu32, 0x84c87814u32, 0x8cc70208u32,
    0x90befffau32, 0xa4506cebu32, 0xbef9a3f7u32, 0xc67178f2u32
]

@OverflowWrapping
func sha256Compress(h: Array<UInt32>, blk: Array<UInt8>, off: Int64, w: Array<UInt32>): Unit {
    var i: Int64 = 0
    while (i < 16) {
        w[i] = loadBE32(blk, off + i * 4)
        i += 1
    }
    while (i < 64) {
        let w15 = w[i - 15]
        let s0 = rotr32(w15, 7) ^ rotr32(w15, 18) ^ (w15 >> 3)
        let w2 = w[i - 2]
        let s1 = rotr32(w2, 17) ^ rotr32(w2, 19) ^ (w2 >> 10)
        w[i] = w[i - 16] + s0 + w[i - 7] + s1
        i += 1
    }
    var a = h[0]
    var b = h[1]
    var c = h[2]
    var d = h[3]
    var e = h[4]
    var f = h[5]
    var g = h[6]
    var hh = h[7]
    i = 0
    while (i < 64) {
        let s1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25)
        let ch = (e & f) ^ ((!e) & g)
        let t1 = hh + s1 + ch + SHA256_K[i] + w[i]
        let s0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22)
        let maj = (a & b) ^ (a & c) ^ (b & c)
        let t2 = s0 + maj
        hh = g
        g = f
        f = e
        e = d + t1
        d = c
        c = b
        b = a
        a = t1 + t2
        i += 1
    }
    h[0] += a
    h[1] += b
    h[2] += c
    h[3] += d
    h[4] += e
    h[5] += f
    h[6] += g
    h[7] += hh
}

@OverflowWrapping
func sha256(data: Array<UInt8>): Array<UInt8> {
    let h: Array<UInt32> = [
        0x6a09e667u32, 0xbb67ae85u32, 0x3c6ef372u32, 0xa54ff53au32,
        0x510e527fu32, 0x9b05688cu32, 0x1f83d9abu32, 0x5be0cd19u32
    ]
    let w = Array<UInt32>(64, repeat: 0u32)
    let n = data.size
    var off: Int64 = 0
    while (off + 64 <= n) {
        sha256Compress(h, data, off, w)
        off += 64
    }
    let rem = n - off
    let pad = Array<UInt8>(128, repeat: 0u8)
    var i: Int64 = 0
    while (i < rem) {
        pad[i] = data[off + i]
        i += 1
    }
    pad[rem] = 0x80u8
    let totalLen = if (rem < 56) { 64 } else { 128 }
    storeBE64(pad, totalLen - 8, UInt64(n) * 8u64)
    sha256Compress(h, pad, 0, w)
    if (totalLen == 128) {
        sha256Compress(h, pad, 64, w)
    }
    let out = Array<UInt8>(32, repeat: 0u8)
    i = 0
    while (i < 8) {
        storeBE32(out, i * 4, h[i])
        i += 1
    }
    return out
}

// ---------- NIST SP 800-38D AES-128/256-GCM (T-tables + 4-bit Shoup GHASH) ----------

let AES_SBOX: Array<UInt8> = [
    0x63u8, 0x7cu8, 0x77u8, 0x7bu8, 0xf2u8, 0x6bu8, 0x6fu8, 0xc5u8, 0x30u8, 0x01u8, 0x67u8, 0x2bu8, 0xfeu8, 0xd7u8, 0xabu8, 0x76u8,
    0xcau8, 0x82u8, 0xc9u8, 0x7du8, 0xfau8, 0x59u8, 0x47u8, 0xf0u8, 0xadu8, 0xd4u8, 0xa2u8, 0xafu8, 0x9cu8, 0xa4u8, 0x72u8, 0xc0u8,
    0xb7u8, 0xfdu8, 0x93u8, 0x26u8, 0x36u8, 0x3fu8, 0xf7u8, 0xccu8, 0x34u8, 0xa5u8, 0xe5u8, 0xf1u8, 0x71u8, 0xd8u8, 0x31u8, 0x15u8,
    0x04u8, 0xc7u8, 0x23u8, 0xc3u8, 0x18u8, 0x96u8, 0x05u8, 0x9au8, 0x07u8, 0x12u8, 0x80u8, 0xe2u8, 0xebu8, 0x27u8, 0xb2u8, 0x75u8,
    0x09u8, 0x83u8, 0x2cu8, 0x1au8, 0x1bu8, 0x6eu8, 0x5au8, 0xa0u8, 0x52u8, 0x3bu8, 0xd6u8, 0xb3u8, 0x29u8, 0xe3u8, 0x2fu8, 0x84u8,
    0x53u8, 0xd1u8, 0x00u8, 0xedu8, 0x20u8, 0xfcu8, 0xb1u8, 0x5bu8, 0x6au8, 0xcbu8, 0xbeu8, 0x39u8, 0x4au8, 0x4cu8, 0x58u8, 0xcfu8,
    0xd0u8, 0xefu8, 0xaau8, 0xfbu8, 0x43u8, 0x4du8, 0x33u8, 0x85u8, 0x45u8, 0xf9u8, 0x02u8, 0x7fu8, 0x50u8, 0x3cu8, 0x9fu8, 0xa8u8,
    0x51u8, 0xa3u8, 0x40u8, 0x8fu8, 0x92u8, 0x9du8, 0x38u8, 0xf5u8, 0xbcu8, 0xb6u8, 0xdau8, 0x21u8, 0x10u8, 0xffu8, 0xf3u8, 0xd2u8,
    0xcdu8, 0x0cu8, 0x13u8, 0xecu8, 0x5fu8, 0x97u8, 0x44u8, 0x17u8, 0xc4u8, 0xa7u8, 0x7eu8, 0x3du8, 0x64u8, 0x5du8, 0x19u8, 0x73u8,
    0x60u8, 0x81u8, 0x4fu8, 0xdcu8, 0x22u8, 0x2au8, 0x90u8, 0x88u8, 0x46u8, 0xeeu8, 0xb8u8, 0x14u8, 0xdeu8, 0x5eu8, 0x0bu8, 0xdbu8,
    0xe0u8, 0x32u8, 0x3au8, 0x0au8, 0x49u8, 0x06u8, 0x24u8, 0x5cu8, 0xc2u8, 0xd3u8, 0xacu8, 0x62u8, 0x91u8, 0x95u8, 0xe4u8, 0x79u8,
    0xe7u8, 0xc8u8, 0x37u8, 0x6du8, 0x8du8, 0xd5u8, 0x4eu8, 0xa9u8, 0x6cu8, 0x56u8, 0xf4u8, 0xeau8, 0x65u8, 0x7au8, 0xaeu8, 0x08u8,
    0xbau8, 0x78u8, 0x25u8, 0x2eu8, 0x1cu8, 0xa6u8, 0xb4u8, 0xc6u8, 0xe8u8, 0xddu8, 0x74u8, 0x1fu8, 0x4bu8, 0xbdu8, 0x8bu8, 0x8au8,
    0x70u8, 0x3eu8, 0xb5u8, 0x66u8, 0x48u8, 0x03u8, 0xf6u8, 0x0eu8, 0x61u8, 0x35u8, 0x57u8, 0xb9u8, 0x86u8, 0xc1u8, 0x1du8, 0x9eu8,
    0xe1u8, 0xf8u8, 0x98u8, 0x11u8, 0x69u8, 0xd9u8, 0x8eu8, 0x94u8, 0x9bu8, 0x1eu8, 0x87u8, 0xe9u8, 0xceu8, 0x55u8, 0x28u8, 0xdfu8,
    0x8cu8, 0xa1u8, 0x89u8, 0x0du8, 0xbfu8, 0xe6u8, 0x42u8, 0x68u8, 0x41u8, 0x99u8, 0x2du8, 0x0fu8, 0xb0u8, 0x54u8, 0xbbu8, 0x16u8
]

let AES_RCON: Array<UInt32> = [
    0x01000000u32, 0x02000000u32, 0x04000000u32, 0x08000000u32,
    0x10000000u32, 0x20000000u32, 0x40000000u32, 0x80000000u32,
    0x1b000000u32, 0x36000000u32
]

let GHASH_RED4: Array<UInt64> = [
    0x0000u64, 0x1c20u64, 0x3840u64, 0x2460u64,
    0x7080u64, 0x6ca0u64, 0x48c0u64, 0x54e0u64,
    0xe100u64, 0xfd20u64, 0xd940u64, 0xc560u64,
    0x9180u64, 0x8da0u64, 0xa9c0u64, 0xb5e0u64
]

@OverflowWrapping
func xtime(x: UInt32): UInt32 {
    let hi = (x >> 7) & 1u32
    return ((x << 1) & 0xFFu32) ^ (hi * 0x1bu32)
}

@OverflowWrapping
func subWord(w: UInt32): UInt32 {
    return (UInt32(AES_SBOX[Int64((w >> 24) & 0xFFu32)]) << 24) |
        (UInt32(AES_SBOX[Int64((w >> 16) & 0xFFu32)]) << 16) |
        (UInt32(AES_SBOX[Int64((w >> 8) & 0xFFu32)]) << 8) |
        UInt32(AES_SBOX[Int64(w & 0xFFu32)])
}

class AesGcm {
    let nr: Int64
    let rk: Array<UInt32>
    let te0: Array<UInt32>
    let te1: Array<UInt32>
    let te2: Array<UInt32>
    let te3: Array<UInt32>
    let ghHi: Array<UInt64>
    let ghLo: Array<UInt64>
    let ctrBlk: Array<UInt8>
    let ksBlk: Array<UInt8>
    let j0Mask: Array<UInt8>
    let lenBlk: Array<UInt8>
    let tagTmp: Array<UInt8>

    @OverflowWrapping
    init(key: Array<UInt8>) {
        let nk = key.size / 4
        this.nr = nk + 6
        let totalWords = 4 * (this.nr + 1)
        this.rk = Array<UInt32>(totalWords, repeat: 0u32)
        var i: Int64 = 0
        while (i < nk) {
            this.rk[i] = loadBE32(key, i * 4)
            i += 1
        }
        while (i < totalWords) {
            var tmp = this.rk[i - 1]
            if (i % nk == 0) {
                tmp = subWord(rotl32(tmp, 8)) ^ AES_RCON[i / nk - 1]
            } else if (nk > 6 && i % nk == 4) {
                tmp = subWord(tmp)
            }
            this.rk[i] = this.rk[i - nk] ^ tmp
            i += 1
        }

        // Precompute 4 AES encryption T-tables
        this.te0 = Array<UInt32>(256, repeat: 0u32)
        this.te1 = Array<UInt32>(256, repeat: 0u32)
        this.te2 = Array<UInt32>(256, repeat: 0u32)
        this.te3 = Array<UInt32>(256, repeat: 0u32)
        i = 0
        while (i < 256) {
            let s1 = UInt32(AES_SBOX[i])
            let s2 = xtime(s1)
            let s3 = s2 ^ s1
            let t0 = (s2 << 24) | (s1 << 16) | (s1 << 8) | s3
            this.te0[i] = t0
            this.te1[i] = rotr32(t0, 8)
            this.te2[i] = rotr32(t0, 16)
            this.te3[i] = rotr32(t0, 24)
            i += 1
        }

        this.ctrBlk = Array<UInt8>(16, repeat: 0u8)
        this.ksBlk = Array<UInt8>(16, repeat: 0u8)
        this.j0Mask = Array<UInt8>(16, repeat: 0u8)
        this.lenBlk = Array<UInt8>(16, repeat: 0u8)
        this.tagTmp = Array<UInt8>(16, repeat: 0u8)
        this.ghHi = Array<UInt64>(16, repeat: 0u64)
        this.ghLo = Array<UInt64>(16, repeat: 0u64)

        // H = AES_K(0^128)
        let zero = Array<UInt8>(16, repeat: 0u8)
        let hBlk = Array<UInt8>(16, repeat: 0u8)
        encryptBlock(zero, hBlk)
        let hHi = loadBE64(hBlk, 0)
        let hLo = loadBE64(hBlk, 8)

        // Build 4-bit Shoup GHASH table: index 8 = H, 4 = H*x, 2 = H*x^2, 1 = H*x^3
        this.ghHi[8] = hHi
        this.ghLo[8] = hLo
        var bit: Int64 = 4
        while (bit >= 1) {
            let pHi = this.ghHi[bit * 2]
            let pLo = this.ghLo[bit * 2]
            let lsb = pLo & 1u64
            let nLo = (pLo >> 1) | ((pHi & 1u64) << 63)
            var nHi = pHi >> 1
            if (lsb != 0u64) {
                nHi ^= 0xe100000000000000u64
            }
            this.ghHi[bit] = nHi
            this.ghLo[bit] = nLo
            bit >>= 1
        }
        var idx: Int64 = 2
        while (idx < 16) {
            var j: Int64 = 1
            while (j < idx) {
                this.ghHi[idx + j] = this.ghHi[idx] ^ this.ghHi[j]
                this.ghLo[idx + j] = this.ghLo[idx] ^ this.ghLo[j]
                j += 1
            }
            idx <<= 1
        }
    }

    @OverflowWrapping
    func encryptBlock(inp: Array<UInt8>, out: Array<UInt8>): Unit {
        var s0 = loadBE32(inp, 0) ^ rk[0]
        var s1 = loadBE32(inp, 4) ^ rk[1]
        var s2 = loadBE32(inp, 8) ^ rk[2]
        var s3 = loadBE32(inp, 12) ^ rk[3]

        var r: Int64 = 1
        var k = 4
        while (r < nr) {
            let t0 = te0[Int64((s0 >> 24) & 0xFFu32)] ^
                te1[Int64((s1 >> 16) & 0xFFu32)] ^
                te2[Int64((s2 >> 8) & 0xFFu32)] ^
                te3[Int64(s3 & 0xFFu32)] ^ rk[k]
            let t1 = te0[Int64((s1 >> 24) & 0xFFu32)] ^
                te1[Int64((s2 >> 16) & 0xFFu32)] ^
                te2[Int64((s3 >> 8) & 0xFFu32)] ^
                te3[Int64(s0 & 0xFFu32)] ^ rk[k + 1]
            let t2 = te0[Int64((s2 >> 24) & 0xFFu32)] ^
                te1[Int64((s3 >> 16) & 0xFFu32)] ^
                te2[Int64((s0 >> 8) & 0xFFu32)] ^
                te3[Int64(s1 & 0xFFu32)] ^ rk[k + 2]
            let t3 = te0[Int64((s3 >> 24) & 0xFFu32)] ^
                te1[Int64((s0 >> 16) & 0xFFu32)] ^
                te2[Int64((s1 >> 8) & 0xFFu32)] ^
                te3[Int64(s2 & 0xFFu32)] ^ rk[k + 3]
            s0 = t0
            s1 = t1
            s2 = t2
            s3 = t3
            k += 4
            r += 1
        }

        let o0 = ((UInt32(AES_SBOX[Int64((s0 >> 24) & 0xFFu32)]) << 24) |
            (UInt32(AES_SBOX[Int64((s1 >> 16) & 0xFFu32)]) << 16) |
            (UInt32(AES_SBOX[Int64((s2 >> 8) & 0xFFu32)]) << 8) |
            UInt32(AES_SBOX[Int64(s3 & 0xFFu32)])) ^ rk[k]
        let o1 = ((UInt32(AES_SBOX[Int64((s1 >> 24) & 0xFFu32)]) << 24) |
            (UInt32(AES_SBOX[Int64((s2 >> 16) & 0xFFu32)]) << 16) |
            (UInt32(AES_SBOX[Int64((s3 >> 8) & 0xFFu32)]) << 8) |
            UInt32(AES_SBOX[Int64(s0 & 0xFFu32)])) ^ rk[k + 1]
        let o2 = ((UInt32(AES_SBOX[Int64((s2 >> 24) & 0xFFu32)]) << 24) |
            (UInt32(AES_SBOX[Int64((s3 >> 16) & 0xFFu32)]) << 16) |
            (UInt32(AES_SBOX[Int64((s0 >> 8) & 0xFFu32)]) << 8) |
            UInt32(AES_SBOX[Int64(s1 & 0xFFu32)])) ^ rk[k + 2]
        let o3 = ((UInt32(AES_SBOX[Int64((s3 >> 24) & 0xFFu32)]) << 24) |
            (UInt32(AES_SBOX[Int64((s0 >> 16) & 0xFFu32)]) << 16) |
            (UInt32(AES_SBOX[Int64((s1 >> 8) & 0xFFu32)]) << 8) |
            UInt32(AES_SBOX[Int64(s2 & 0xFFu32)])) ^ rk[k + 3]
        storeBE32(out, 0, o0)
        storeBE32(out, 4, o1)
        storeBE32(out, 8, o2)
        storeBE32(out, 12, o3)
    }

    @OverflowWrapping
    func ghashMul(xHi: UInt64, xLo: UInt64): (UInt64, UInt64) {
        var zHi: UInt64 = 0u64
        var zLo: UInt64 = 0u64
        var i: Int64 = 0
        while (i < 16) {
            let nib = Int64((xLo >> (i * 4)) & 0xFu64)
            let rem = Int64(zLo & 0xFu64)
            zLo = (zLo >> 4) | (zHi << 60)
            zHi = (zHi >> 4) ^ (GHASH_RED4[rem] << 48)
            zHi ^= ghHi[nib]
            zLo ^= ghLo[nib]
            i += 1
        }
        i = 0
        while (i < 16) {
            let nib = Int64((xHi >> (i * 4)) & 0xFu64)
            let rem = Int64(zLo & 0xFu64)
            zLo = (zLo >> 4) | (zHi << 60)
            zHi = (zHi >> 4) ^ (GHASH_RED4[rem] << 48)
            zHi ^= ghHi[nib]
            zLo ^= ghLo[nib]
            i += 1
        }
        return (zHi, zLo)
    }

    @OverflowWrapping
    func ghashUpdate(yHiIn: UInt64, yLoIn: UInt64, data: Array<UInt8>, dataLen: Int64): (UInt64, UInt64) {
        var yHi = yHiIn
        var yLo = yLoIn
        var off: Int64 = 0
        while (off + 16 <= dataLen) {
            let bHi = loadBE64(data, off)
            let bLo = loadBE64(data, off + 8)
            let (nHi, nLo) = ghashMul(yHi ^ bHi, yLo ^ bLo)
            yHi = nHi
            yLo = nLo
            off += 16
        }
        let rem = dataLen - off
        if (rem > 0) {
            var i: Int64 = 0
            while (i < 16) {
                lenBlk[i] = if (i < rem) { data[off + i] } else { 0u8 }
                i += 1
            }
            let bHi = loadBE64(lenBlk, 0)
            let bLo = loadBE64(lenBlk, 8)
            let (nHi, nLo) = ghashMul(yHi ^ bHi, yLo ^ bLo)
            yHi = nHi
            yLo = nLo
        }
        return (yHi, yLo)
    }

    @OverflowWrapping
    func sealInto(out: Array<UInt8>, nonce: Array<UInt8>, pt: Array<UInt8>, aad: Array<UInt8>): Unit {
        var i: Int64 = 0
        while (i < 12) {
            ctrBlk[i] = nonce[i]
            i += 1
        }
        ctrBlk[12] = 0u8
        ctrBlk[13] = 0u8
        ctrBlk[14] = 0u8
        ctrBlk[15] = 1u8
        encryptBlock(ctrBlk, j0Mask)

        let n = pt.size
        var ctr: UInt32 = 2u32
        var off: Int64 = 0
        while (off + 16 <= n) {
            storeBE32(ctrBlk, 12, ctr)
            encryptBlock(ctrBlk, ksBlk)
            var j: Int64 = 0
            while (j < 16) {
                out[off + j] = pt[off + j] ^ ksBlk[j]
                j += 1
            }
            ctr += 1u32
            off += 16
        }
        if (off < n) {
            storeBE32(ctrBlk, 12, ctr)
            encryptBlock(ctrBlk, ksBlk)
            var j: Int64 = 0
            while (off + j < n) {
                out[off + j] = pt[off + j] ^ ksBlk[j]
                j += 1
            }
        }

        let (yHi1, yLo1) = ghashUpdate(0u64, 0u64, aad, aad.size)
        let (yHi2, yLo2) = ghashUpdate(yHi1, yLo1, out, n)
        let (yHi3, yLo3) = ghashMul(yHi2 ^ (UInt64(aad.size) * 8u64), yLo2 ^ (UInt64(n) * 8u64))
        storeBE64(tagTmp, 0, yHi3)
        storeBE64(tagTmp, 8, yLo3)
        i = 0
        while (i < 16) {
            out[n + i] = tagTmp[i] ^ j0Mask[i]
            i += 1
        }
    }

    @OverflowWrapping
    func openInto(out: Array<UInt8>, nonce: Array<UInt8>, sealed: Array<UInt8>, aad: Array<UInt8>): Bool {
        let n = sealed.size - 16
        var i: Int64 = 0
        while (i < 12) {
            ctrBlk[i] = nonce[i]
            i += 1
        }
        ctrBlk[12] = 0u8
        ctrBlk[13] = 0u8
        ctrBlk[14] = 0u8
        ctrBlk[15] = 1u8
        encryptBlock(ctrBlk, j0Mask)

        let (yHi1, yLo1) = ghashUpdate(0u64, 0u64, aad, aad.size)
        let (yHi2, yLo2) = ghashUpdate(yHi1, yLo1, sealed, n)
        let (yHi3, yLo3) = ghashMul(yHi2 ^ (UInt64(aad.size) * 8u64), yLo2 ^ (UInt64(n) * 8u64))
        storeBE64(tagTmp, 0, yHi3)
        storeBE64(tagTmp, 8, yLo3)
        var diff: UInt8 = 0u8
        i = 0
        while (i < 16) {
            diff |= (tagTmp[i] ^ j0Mask[i]) ^ sealed[n + i]
            i += 1
        }
        if (diff != 0u8) {
            return false
        }

        var ctr: UInt32 = 2u32
        var off: Int64 = 0
        while (off + 16 <= n) {
            storeBE32(ctrBlk, 12, ctr)
            encryptBlock(ctrBlk, ksBlk)
            var j: Int64 = 0
            while (j < 16) {
                out[off + j] = sealed[off + j] ^ ksBlk[j]
                j += 1
            }
            ctr += 1u32
            off += 16
        }
        if (off < n) {
            storeBE32(ctrBlk, 12, ctr)
            encryptBlock(ctrBlk, ksBlk)
            var j: Int64 = 0
            while (off + j < n) {
                out[off + j] = sealed[off + j] ^ ksBlk[j]
                j += 1
            }
        }
        return true
    }
}

// ---------- RFC 8439 ChaCha20-Poly1305 ----------

class ChaCha20Poly1305 {
    let k0: UInt32
    let k1: UInt32
    let k2: UInt32
    let k3: UInt32
    let k4: UInt32
    let k5: UInt32
    let k6: UInt32
    let k7: UInt32
    let blockBuf: Array<UInt8>
    let tagBuf: Array<UInt8>
    let tailBlk: Array<UInt8>

    init(key: Array<UInt8>) {
        this.k0 = loadLE32(key, 0)
        this.k1 = loadLE32(key, 4)
        this.k2 = loadLE32(key, 8)
        this.k3 = loadLE32(key, 12)
        this.k4 = loadLE32(key, 16)
        this.k5 = loadLE32(key, 20)
        this.k6 = loadLE32(key, 24)
        this.k7 = loadLE32(key, 28)
        this.blockBuf = Array<UInt8>(64, repeat: 0u8)
        this.tagBuf = Array<UInt8>(16, repeat: 0u8)
        this.tailBlk = Array<UInt8>(16, repeat: 0u8)
    }

    @OverflowWrapping
    func chachaBlock(n0: UInt32, n1: UInt32, n2: UInt32, counter: UInt32, out: Array<UInt8>): Unit {
        let s0: UInt32 = 0x61707865u32
        let s1: UInt32 = 0x3320646eu32
        let s2: UInt32 = 0x79622d32u32
        let s3: UInt32 = 0x6b206574u32

        var x0 = s0
        var x1 = s1
        var x2 = s2
        var x3 = s3
        var x4 = k0
        var x5 = k1
        var x6 = k2
        var x7 = k3
        var x8 = k4
        var x9 = k5
        var x10 = k6
        var x11 = k7
        var x12 = counter
        var x13 = n0
        var x14 = n1
        var x15 = n2

        var r: Int64 = 0
        while (r < 10) {
            // Column rounds
            x0 += x4; x12 = rotl32(x12 ^ x0, 16); x8 += x12; x4 = rotl32(x4 ^ x8, 12)
            x0 += x4; x12 = rotl32(x12 ^ x0, 8);  x8 += x12; x4 = rotl32(x4 ^ x8, 7)

            x1 += x5; x13 = rotl32(x13 ^ x1, 16); x9 += x13; x5 = rotl32(x5 ^ x9, 12)
            x1 += x5; x13 = rotl32(x13 ^ x1, 8);  x9 += x13; x5 = rotl32(x5 ^ x9, 7)

            x2 += x6; x14 = rotl32(x14 ^ x2, 16); x10 += x14; x6 = rotl32(x6 ^ x10, 12)
            x2 += x6; x14 = rotl32(x14 ^ x2, 8);  x10 += x14; x6 = rotl32(x6 ^ x10, 7)

            x3 += x7; x15 = rotl32(x15 ^ x3, 16); x11 += x15; x7 = rotl32(x7 ^ x11, 12)
            x3 += x7; x15 = rotl32(x15 ^ x3, 8);  x11 += x15; x7 = rotl32(x7 ^ x11, 7)

            // Diagonal rounds
            x0 += x5; x15 = rotl32(x15 ^ x0, 16); x10 += x15; x5 = rotl32(x5 ^ x10, 12)
            x0 += x5; x15 = rotl32(x15 ^ x0, 8);  x10 += x15; x5 = rotl32(x5 ^ x10, 7)

            x1 += x6; x12 = rotl32(x12 ^ x1, 16); x11 += x12; x6 = rotl32(x6 ^ x11, 12)
            x1 += x6; x12 = rotl32(x12 ^ x1, 8);  x11 += x12; x6 = rotl32(x6 ^ x11, 7)

            x2 += x7; x13 = rotl32(x13 ^ x2, 16); x8 += x13; x7 = rotl32(x7 ^ x8, 12)
            x2 += x7; x13 = rotl32(x13 ^ x2, 8);  x8 += x13; x7 = rotl32(x7 ^ x8, 7)

            x3 += x4; x14 = rotl32(x14 ^ x3, 16); x9 += x14; x4 = rotl32(x4 ^ x9, 12)
            x3 += x4; x14 = rotl32(x14 ^ x3, 8);  x9 += x14; x4 = rotl32(x4 ^ x9, 7)
            r += 1
        }

        storeLE32(out, 0, x0 + s0)
        storeLE32(out, 4, x1 + s1)
        storeLE32(out, 8, x2 + s2)
        storeLE32(out, 12, x3 + s3)
        storeLE32(out, 16, x4 + k0)
        storeLE32(out, 20, x5 + k1)
        storeLE32(out, 24, x6 + k2)
        storeLE32(out, 28, x7 + k3)
        storeLE32(out, 32, x8 + k4)
        storeLE32(out, 36, x9 + k5)
        storeLE32(out, 40, x10 + k6)
        storeLE32(out, 44, x11 + k7)
        storeLE32(out, 48, x12 + counter)
        storeLE32(out, 52, x13 + n0)
        storeLE32(out, 56, x14 + n1)
        storeLE32(out, 60, x15 + n2)
    }

    @OverflowWrapping
    func poly1305Tag(
        otk: Array<UInt8>,
        aad: Array<UInt8>,
        ct: Array<UInt8>,
        ctLen: Int64,
        outTag: Array<UInt8>
    ): Unit {
        // Radix 2^26 Poly1305 (Donna-32 in UInt64 limbs)
        let r0 = UInt64(loadLE32(otk, 0)) & 0x3ffffffu64
        let r1 = (UInt64(loadLE32(otk, 3)) >> 2) & 0x3ffff03u64
        let r2 = (UInt64(loadLE32(otk, 6)) >> 4) & 0x3ffc0ffu64
        let r3 = (UInt64(loadLE32(otk, 9)) >> 6) & 0x3f03fffu64
        let r4 = (UInt64(loadLE32(otk, 12)) >> 8) & 0x00fffffu64

        let s1 = r1 * 5u64
        let s2 = r2 * 5u64
        let s3 = r3 * 5u64
        let s4 = r4 * 5u64

        var h0: UInt64 = 0u64
        var h1: UInt64 = 0u64
        var h2: UInt64 = 0u64
        var h3: UInt64 = 0u64
        var h4: UInt64 = 0u64

        func feedBlock(blk: Array<UInt8>, off: Int64): Unit {
            h0 += UInt64(loadLE32(blk, off)) & 0x3ffffffu64
            h1 += (UInt64(loadLE32(blk, off + 3)) >> 2) & 0x3ffffffu64
            h2 += (UInt64(loadLE32(blk, off + 6)) >> 4) & 0x3ffffffu64
            h3 += (UInt64(loadLE32(blk, off + 9)) >> 6) & 0x3ffffffu64
            h4 += (UInt64(loadLE32(blk, off + 12)) >> 8) | (1u64 << 24)

            let d0 = h0 * r0 + h1 * s4 + h2 * s3 + h3 * s2 + h4 * s1
            let d1 = h0 * r1 + h1 * r0 + h2 * s4 + h3 * s3 + h4 * s2
            let d2 = h0 * r2 + h1 * r1 + h2 * r0 + h3 * s4 + h4 * s3
            let d3 = h0 * r3 + h1 * r2 + h2 * r1 + h3 * r0 + h4 * s4
            let d4 = h0 * r4 + h1 * r3 + h2 * r2 + h3 * r1 + h4 * r0

            var c = d0 >> 26
            h0 = d0 & 0x3ffffffu64
            let d1c = d1 + c
            c = d1c >> 26
            h1 = d1c & 0x3ffffffu64
            let d2c = d2 + c
            c = d2c >> 26
            h2 = d2c & 0x3ffffffu64
            let d3c = d3 + c
            c = d3c >> 26
            h3 = d3c & 0x3ffffffu64
            let d4c = d4 + c
            c = d4c >> 26
            h4 = d4c & 0x3ffffffu64
            h0 += c * 5u64
            c = h0 >> 26
            h0 &= 0x3ffffffu64
            h1 += c
        }

        // 1. AAD + pad16
        var off: Int64 = 0
        while (off + 16 <= aad.size) {
            feedBlock(aad, off)
            off += 16
        }
        if (off < aad.size) {
            let rem = aad.size - off
            var i: Int64 = 0
            while (i < 16) {
                tailBlk[i] = if (i < rem) { aad[off + i] } else { 0u8 }
                i += 1
            }
            feedBlock(tailBlk, 0)
        }

        // 2. Ciphertext + pad16
        off = 0
        while (off + 16 <= ctLen) {
            feedBlock(ct, off)
            off += 16
        }
        if (off < ctLen) {
            let rem = ctLen - off
            var i: Int64 = 0
            while (i < 16) {
                tailBlk[i] = if (i < rem) { ct[off + i] } else { 0u8 }
                i += 1
            }
            feedBlock(tailBlk, 0)
        }

        // 3. Lengths (le64(aad.size) || le64(ctLen))
        storeLE64(tailBlk, 0, UInt64(aad.size))
        storeLE64(tailBlk, 8, UInt64(ctLen))
        feedBlock(tailBlk, 0)

        // Finalize: full carry + conditional subtract p = 2^130 - 5
        var c = h1 >> 26; h1 &= 0x3ffffffu64
        h2 += c; c = h2 >> 26; h2 &= 0x3ffffffu64
        h3 += c; c = h3 >> 26; h3 &= 0x3ffffffu64
        h4 += c; c = h4 >> 26; h4 &= 0x3ffffffu64
        h0 += c * 5u64; c = h0 >> 26; h0 &= 0x3ffffffu64
        h1 += c

        var g0 = h0 + 5u64; c = g0 >> 26; g0 &= 0x3ffffffu64
        var g1 = h1 + c; c = g1 >> 26; g1 &= 0x3ffffffu64
        var g2 = h2 + c; c = g2 >> 26; g2 &= 0x3ffffffu64
        var g3 = h3 + c; c = g3 >> 26; g3 &= 0x3ffffffu64
        let g4 = h4 + c - (1u64 << 26)

        var mask = (g4 >> 63) - 1u64
        g0 &= mask; g1 &= mask; g2 &= mask; g3 &= mask
        let g4m = g4 & mask
        mask = !mask
        h0 = (h0 & mask) | g0
        h1 = (h1 & mask) | g1
        h2 = (h2 & mask) | g2
        h3 = (h3 & mask) | g3
        h4 = (h4 & mask) | g4m

        let f0 = ((h0) | (h1 << 26)) & 0xffffffffu64
        let f1 = ((h1 >> 6) | (h2 << 20)) & 0xffffffffu64
        let f2 = ((h2 >> 12) | (h3 << 14)) & 0xffffffffu64
        let f3 = ((h3 >> 18) | (h4 << 8)) & 0xffffffffu64

        var a0 = f0 + UInt64(loadLE32(otk, 16))
        var a1 = f1 + UInt64(loadLE32(otk, 20)) + (a0 >> 32)
        var a2 = f2 + UInt64(loadLE32(otk, 24)) + (a1 >> 32)
        let a3 = f3 + UInt64(loadLE32(otk, 28)) + (a2 >> 32)

        storeLE32(outTag, 0, UInt32(a0 & 0xffffffffu64))
        storeLE32(outTag, 4, UInt32(a1 & 0xffffffffu64))
        storeLE32(outTag, 8, UInt32(a2 & 0xffffffffu64))
        storeLE32(outTag, 12, UInt32(a3 & 0xffffffffu64))
    }

    @OverflowWrapping
    func sealInto(out: Array<UInt8>, nonce: Array<UInt8>, pt: Array<UInt8>, aad: Array<UInt8>): Unit {
        let n0 = loadLE32(nonce, 0)
        let n1 = loadLE32(nonce, 4)
        let n2 = loadLE32(nonce, 8)
        let otk = Array<UInt8>(64, repeat: 0u8)
        chachaBlock(n0, n1, n2, 0u32, otk)

        let n = pt.size
        var ctr: UInt32 = 1u32
        var off: Int64 = 0
        while (off + 64 <= n) {
            chachaBlock(n0, n1, n2, ctr, blockBuf)
            var j: Int64 = 0
            while (j < 64) {
                out[off + j] = pt[off + j] ^ blockBuf[j]
                j += 1
            }
            ctr += 1u32
            off += 64
        }
        if (off < n) {
            chachaBlock(n0, n1, n2, ctr, blockBuf)
            var j: Int64 = 0
            while (off + j < n) {
                out[off + j] = pt[off + j] ^ blockBuf[j]
                j += 1
            }
        }

        poly1305Tag(otk, aad, out, n, tagBuf)
        var i: Int64 = 0
        while (i < 16) {
            out[n + i] = tagBuf[i]
            i += 1
        }
    }

    @OverflowWrapping
    func openInto(out: Array<UInt8>, nonce: Array<UInt8>, sealed: Array<UInt8>, aad: Array<UInt8>): Bool {
        let n = sealed.size - 16
        let n0 = loadLE32(nonce, 0)
        let n1 = loadLE32(nonce, 4)
        let n2 = loadLE32(nonce, 8)
        let otk = Array<UInt8>(64, repeat: 0u8)
        chachaBlock(n0, n1, n2, 0u32, otk)

        poly1305Tag(otk, aad, sealed, n, tagBuf)
        var diff: UInt8 = 0u8
        var i: Int64 = 0
        while (i < 16) {
            diff |= tagBuf[i] ^ sealed[n + i]
            i += 1
        }
        if (diff != 0u8) {
            return false
        }

        var ctr: UInt32 = 1u32
        var off: Int64 = 0
        while (off + 64 <= n) {
            chachaBlock(n0, n1, n2, ctr, blockBuf)
            var j: Int64 = 0
            while (j < 64) {
                out[off + j] = sealed[off + j] ^ blockBuf[j]
                j += 1
            }
            ctr += 1u32
            off += 64
        }
        if (off < n) {
            chachaBlock(n0, n1, n2, ctr, blockBuf)
            var j: Int64 = 0
            while (off + j < n) {
                out[off + j] = sealed[off + j] ^ blockBuf[j]
                j += 1
            }
        }
        return true
    }
}

func benchSha256(buf: Array<UInt8>): (String, Int64, Float64) {
    let t0 = MonoTime.now()
    let digest = sha256(buf)
    let ns = (MonoTime.now() - t0).toNanoseconds()
    let ms = ns / 1000000
    let secs = if (ns > 0) { Float64(ns) / 1000000000.0 } else { 0.000001 }
    let mbps = Float64(buf.size) / (1024.0 * 1024.0) / secs
    return (hexEncode(digest, 0, 32), ms, mbps)
}

func benchAesGcm(
    gcm: AesGcm,
    nonce: Array<UInt8>,
    pt: Array<UInt8>,
    aad: Array<UInt8>,
    rounds: Int64
): (String, Int64, Int64, Float64, Float64, Bool) {
    let sealed = Array<UInt8>(pt.size + 16, repeat: 0u8)
    let opened = Array<UInt8>(pt.size, repeat: 0u8)

    let tSeal0 = MonoTime.now()
    var r: Int64 = 0
    while (r < rounds) {
        gcm.sealInto(sealed, nonce, pt, aad)
        r += 1
    }
    let sealNs = (MonoTime.now() - tSeal0).toNanoseconds()
    let tagHex = hexEncode(sealed, pt.size, 16)

    let tOpen0 = MonoTime.now()
    r = 0
    while (r < rounds) {
        if (!gcm.openInto(opened, nonce, sealed, aad)) {
            return ("", 0, 0, 0.0, 0.0, false)
        }
        r += 1
    }
    let openNs = (MonoTime.now() - tOpen0).toNanoseconds()

    let ok = opened.size == pt.size && opened[0] == pt[0] && opened[pt.size - 1] == pt[pt.size - 1]
    let totalBytes = Float64(pt.size * rounds)
    let sealSecs = if (sealNs > 0) { Float64(sealNs) / 1000000000.0 } else { 0.000001 }
    let openSecs = if (openNs > 0) { Float64(openNs) / 1000000000.0 } else { 0.000001 }
    return (tagHex, sealNs / 1000000, openNs / 1000000, totalBytes / (1024.0 * 1024.0) / sealSecs, totalBytes / (1024.0 * 1024.0) / openSecs, ok)
}

func benchChaCha20Poly1305(
    aead: ChaCha20Poly1305,
    nonce: Array<UInt8>,
    pt: Array<UInt8>,
    aad: Array<UInt8>,
    rounds: Int64
): (String, Int64, Int64, Float64, Float64, Bool) {
    let sealed = Array<UInt8>(pt.size + 16, repeat: 0u8)
    let opened = Array<UInt8>(pt.size, repeat: 0u8)

    let tSeal0 = MonoTime.now()
    var r: Int64 = 0
    while (r < rounds) {
        aead.sealInto(sealed, nonce, pt, aad)
        r += 1
    }
    let sealNs = (MonoTime.now() - tSeal0).toNanoseconds()
    let tagHex = hexEncode(sealed, pt.size, 16)

    let tOpen0 = MonoTime.now()
    r = 0
    while (r < rounds) {
        if (!aead.openInto(opened, nonce, sealed, aad)) {
            return ("", 0, 0, 0.0, 0.0, false)
        }
        r += 1
    }
    let openNs = (MonoTime.now() - tOpen0).toNanoseconds()

    let ok = opened.size == pt.size && opened[0] == pt[0] && opened[pt.size - 1] == pt[pt.size - 1]
    let totalBytes = Float64(pt.size * rounds)
    let sealSecs = if (sealNs > 0) { Float64(sealNs) / 1000000000.0 } else { 0.000001 }
    let openSecs = if (openNs > 0) { Float64(openNs) / 1000000000.0 } else { 0.000001 }
    return (tagHex, sealNs / 1000000, openNs / 1000000, totalBytes / (1024.0 * 1024.0) / sealSecs, totalBytes / (1024.0 * 1024.0) / openSecs, ok)
}

main(): Int64 {
    let shaSize: Int64 = 32 * 1024 * 1024
    let shaBuf = makePatternBytes(shaSize)

    let gcmChunkSize: Int64 = 64 * 1024
    let gcmRounds: Int64 = 512
    let gcmPt = makePatternBytes(gcmChunkSize)
    let aad = "lin-crypto-bench-aad-v1".toArray()
    let nonce: Array<UInt8> = [
        0x01u8, 0x02u8, 0x03u8, 0x04u8, 0x05u8, 0x06u8, 0x07u8, 0x08u8, 0x09u8, 0x0au8, 0x0bu8, 0x0cu8
    ]
    let key128: Array<UInt8> = [
        0x10u8, 0x11u8, 0x12u8, 0x13u8, 0x14u8, 0x15u8, 0x16u8, 0x17u8,
        0x18u8, 0x19u8, 0x1au8, 0x1bu8, 0x1cu8, 0x1du8, 0x1eu8, 0x1fu8
    ]
    let key256: Array<UInt8> = [
        0x20u8, 0x21u8, 0x22u8, 0x23u8, 0x24u8, 0x25u8, 0x26u8, 0x27u8,
        0x28u8, 0x29u8, 0x2au8, 0x2bu8, 0x2cu8, 0x2du8, 0x2eu8, 0x2fu8,
        0x30u8, 0x31u8, 0x32u8, 0x33u8, 0x34u8, 0x35u8, 0x36u8, 0x37u8,
        0x38u8, 0x39u8, 0x3au8, 0x3bu8, 0x3cu8, 0x3du8, 0x3eu8, 0x3fu8
    ]

    let gcm128 = AesGcm(key128)
    let gcm256 = AesGcm(key256)
    let chacha = ChaCha20Poly1305(key256)

    let t0 = MonoTime.now()
    let (shaHex, shaMs, shaMbps) = benchSha256(shaBuf)
    let (tag128, seal128Ms, open128Ms, seal128Mbps, open128Mbps, ok128) = benchAesGcm(gcm128, nonce, gcmPt, aad, gcmRounds)
    let (tag256, seal256Ms, open256Ms, seal256Mbps, open256Mbps, ok256) = benchAesGcm(gcm256, nonce, gcmPt, aad, gcmRounds)
    let (tagCc, sealCcMs, openCcMs, sealCcMbps, openCcMbps, okCc) = benchChaCha20Poly1305(chacha, nonce, gcmPt, aad, gcmRounds)
    let elapsedMs = (MonoTime.now() - t0).toMilliseconds()

    println("sha256_32mib ms=${shaMs} mbps=${shaMbps} digest=${shaHex}")
    println("aes128_gcm_32mib seal_ms=${seal128Ms} seal_mbps=${seal128Mbps} open_ms=${open128Ms} open_mbps=${open128Mbps} tag=${tag128}")
    println("aes256_gcm_32mib seal_ms=${seal256Ms} seal_mbps=${seal256Mbps} open_ms=${open256Ms} open_mbps=${open256Mbps} tag=${tag256}")
    println("chacha20_poly1305_32mib seal_ms=${sealCcMs} seal_mbps=${sealCcMbps} open_ms=${openCcMs} open_mbps=${openCcMbps} tag=${tagCc}")
    println("elapsed_ms=${elapsedMs}")

    let expectedSha = "245e4be432961dc68bda4234abed2f922aff97629469db646108ef964b651491"
    let expectedTag128 = "065f3b51cd8a0fd09d53b4221d93cbfa"
    let expectedTag256 = "c4a4d20dad9e18f2ab46e1ecd0742adc"
    let expectedTagCc = "53293565f11fd3725d96832b2a9fcb88"
    if (shaHex == expectedSha && tag128 == expectedTag128 && tag256 == expectedTag256 &&
            tagCc == expectedTagCc && ok128 && ok256 && okCc) {
        return 0
    }
    return 1
}
