// Cryptography Throughput Benchmark
// Exercises SHA-256 large-block hashing, AES-128/256-GCM (crypto/sha256, crypto/aes, crypto/cipher),
// and RFC 8439 ChaCha20-Poly1305 (pure Go standard library, zero third-party dependencies).
package main

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"fmt"
	"math/bits"
	"os"
	"time"
)

func makePatternBytes(n int) []byte {
	buf := make([]byte, n)
	for i := 0; i < n; i++ {
		buf[i] = byte((i*131 + 17) & 0xFF)
	}
	return buf
}

func benchSha256(buf []byte) (string, int64, float64) {
	t0 := time.Now()
	digest := sha256.Sum256(buf)
	ns := time.Since(t0).Nanoseconds()
	ms := ns / 1000000
	secs := float64(ns) / 1e9
	if secs <= 0 {
		secs = 1e-6
	}
	mbps := float64(len(buf)) / (1024.0 * 1024.0) / secs
	return hex.EncodeToString(digest[:]), ms, mbps
}

func benchAEAD(aead cipher.AEAD, nonce, pt, aad []byte, rounds int) (string, int64, int64, float64, float64, bool) {
	sealed := make([]byte, 0, len(pt)+16)
	opened := make([]byte, 0, len(pt))

	tSeal0 := time.Now()
	for r := 0; r < rounds; r++ {
		sealed = aead.Seal(sealed[:0], nonce, pt, aad)
	}
	sealNs := time.Since(tSeal0).Nanoseconds()

	tagHex := hex.EncodeToString(sealed[len(pt) : len(pt)+16])

	tOpen0 := time.Now()
	for r := 0; r < rounds; r++ {
		var err error
		opened, err = aead.Open(opened[:0], nonce, sealed, aad)
		if err != nil {
			return "", 0, 0, 0, 0, false
		}
	}
	openNs := time.Since(tOpen0).Nanoseconds()

	ok := len(opened) == len(pt) && opened[0] == pt[0] && opened[len(pt)-1] == pt[len(pt)-1]
	totalBytes := float64(len(pt) * rounds)
	sealSecs := float64(sealNs) / 1e9
	if sealSecs <= 0 {
		sealSecs = 1e-6
	}
	openSecs := float64(openNs) / 1e9
	if openSecs <= 0 {
		openSecs = 1e-6
	}
	sealMbps := totalBytes / (1024.0 * 1024.0) / sealSecs
	openMbps := totalBytes / (1024.0 * 1024.0) / openSecs
	return tagHex, sealNs / 1000000, openNs / 1000000, sealMbps, openMbps, ok
}

// Pure-stdlib RFC 8439 ChaCha20-Poly1305 (Go stdlib omits x/crypto/chacha20poly1305).
type chacha20Poly1305 struct {
	key [8]uint32
}

var errAuthFailed = errors.New("chacha20poly1305: message authentication failed")

func newChaCha20Poly1305(key []byte) (*chacha20Poly1305, error) {
	if len(key) != 32 {
		return nil, errors.New("chacha20poly1305: bad key length")
	}
	c := &chacha20Poly1305{}
	for i := 0; i < 8; i++ {
		c.key[i] = binary.LittleEndian.Uint32(key[i*4:])
	}
	return c, nil
}

func (c *chacha20Poly1305) NonceSize() int { return 12 }
func (c *chacha20Poly1305) Overhead() int  { return 16 }

func chacha20Block(key *[8]uint32, counter uint32, nonce [3]uint32, out *[64]byte) {
	const (
		j0 = 0x61707865
		j1 = 0x3320646e
		j2 = 0x79622d32
		j3 = 0x6b206574
	)
	x0, x1, x2, x3 := uint32(j0), uint32(j1), uint32(j2), uint32(j3)
	x4, x5, x6, x7 := key[0], key[1], key[2], key[3]
	x8, x9, x10, x11 := key[4], key[5], key[6], key[7]
	x12, x13, x14, x15 := counter, nonce[0], nonce[1], nonce[2]

	for i := 0; i < 10; i++ {
		// Column rounds
		x0 += x4
		x12 = bits.RotateLeft32(x12^x0, 16)
		x8 += x12
		x4 = bits.RotateLeft32(x4^x8, 12)
		x0 += x4
		x12 = bits.RotateLeft32(x12^x0, 8)
		x8 += x12
		x4 = bits.RotateLeft32(x4^x8, 7)

		x1 += x5
		x13 = bits.RotateLeft32(x13^x1, 16)
		x9 += x13
		x5 = bits.RotateLeft32(x5^x9, 12)
		x1 += x5
		x13 = bits.RotateLeft32(x13^x1, 8)
		x9 += x13
		x5 = bits.RotateLeft32(x5^x9, 7)

		x2 += x6
		x14 = bits.RotateLeft32(x14^x2, 16)
		x10 += x14
		x6 = bits.RotateLeft32(x6^x10, 12)
		x2 += x6
		x14 = bits.RotateLeft32(x14^x2, 8)
		x10 += x14
		x6 = bits.RotateLeft32(x6^x10, 7)

		x3 += x7
		x15 = bits.RotateLeft32(x15^x3, 16)
		x11 += x15
		x7 = bits.RotateLeft32(x7^x11, 12)
		x3 += x7
		x15 = bits.RotateLeft32(x15^x3, 8)
		x11 += x15
		x7 = bits.RotateLeft32(x7^x11, 7)

		// Diagonal rounds
		x0 += x5
		x15 = bits.RotateLeft32(x15^x0, 16)
		x10 += x15
		x5 = bits.RotateLeft32(x5^x10, 12)
		x0 += x5
		x15 = bits.RotateLeft32(x15^x0, 8)
		x10 += x15
		x5 = bits.RotateLeft32(x5^x10, 7)

		x1 += x6
		x12 = bits.RotateLeft32(x12^x1, 16)
		x11 += x12
		x6 = bits.RotateLeft32(x6^x11, 12)
		x1 += x6
		x12 = bits.RotateLeft32(x12^x1, 8)
		x11 += x12
		x6 = bits.RotateLeft32(x6^x11, 7)

		x2 += x7
		x13 = bits.RotateLeft32(x13^x2, 16)
		x8 += x13
		x7 = bits.RotateLeft32(x7^x8, 12)
		x2 += x7
		x13 = bits.RotateLeft32(x13^x2, 8)
		x8 += x13
		x7 = bits.RotateLeft32(x7^x8, 7)

		x3 += x4
		x14 = bits.RotateLeft32(x14^x3, 16)
		x9 += x14
		x4 = bits.RotateLeft32(x4^x9, 12)
		x3 += x4
		x14 = bits.RotateLeft32(x14^x3, 8)
		x9 += x14
		x4 = bits.RotateLeft32(x4^x9, 7)
	}

	binary.LittleEndian.PutUint32(out[0:], x0+j0)
	binary.LittleEndian.PutUint32(out[4:], x1+j1)
	binary.LittleEndian.PutUint32(out[8:], x2+j2)
	binary.LittleEndian.PutUint32(out[12:], x3+j3)
	binary.LittleEndian.PutUint32(out[16:], x4+key[0])
	binary.LittleEndian.PutUint32(out[20:], x5+key[1])
	binary.LittleEndian.PutUint32(out[24:], x6+key[2])
	binary.LittleEndian.PutUint32(out[28:], x7+key[3])
	binary.LittleEndian.PutUint32(out[32:], x8+key[4])
	binary.LittleEndian.PutUint32(out[36:], x9+key[5])
	binary.LittleEndian.PutUint32(out[40:], x10+key[6])
	binary.LittleEndian.PutUint32(out[44:], x11+key[7])
	binary.LittleEndian.PutUint32(out[48:], x12+counter)
	binary.LittleEndian.PutUint32(out[52:], x13+nonce[0])
	binary.LittleEndian.PutUint32(out[56:], x14+nonce[1])
	binary.LittleEndian.PutUint32(out[60:], x15+nonce[2])
}

func chacha20XOR(dst, src []byte, key *[8]uint32, counter uint32, nonce [3]uint32) {
	var ks [64]byte
	i := 0
	for i+64 <= len(src) {
		chacha20Block(key, counter, nonce, &ks)
		counter++
		d := dst[i : i+64]
		s := src[i : i+64]
		binary.LittleEndian.PutUint64(d[0:], binary.LittleEndian.Uint64(s[0:])^binary.LittleEndian.Uint64(ks[0:]))
		binary.LittleEndian.PutUint64(d[8:], binary.LittleEndian.Uint64(s[8:])^binary.LittleEndian.Uint64(ks[8:]))
		binary.LittleEndian.PutUint64(d[16:], binary.LittleEndian.Uint64(s[16:])^binary.LittleEndian.Uint64(ks[16:]))
		binary.LittleEndian.PutUint64(d[24:], binary.LittleEndian.Uint64(s[24:])^binary.LittleEndian.Uint64(ks[24:]))
		binary.LittleEndian.PutUint64(d[32:], binary.LittleEndian.Uint64(s[32:])^binary.LittleEndian.Uint64(ks[32:]))
		binary.LittleEndian.PutUint64(d[40:], binary.LittleEndian.Uint64(s[40:])^binary.LittleEndian.Uint64(ks[40:]))
		binary.LittleEndian.PutUint64(d[48:], binary.LittleEndian.Uint64(s[48:])^binary.LittleEndian.Uint64(ks[48:]))
		binary.LittleEndian.PutUint64(d[56:], binary.LittleEndian.Uint64(s[56:])^binary.LittleEndian.Uint64(ks[56:]))
		i += 64
	}
	if i < len(src) {
		chacha20Block(key, counter, nonce, &ks)
		for j := 0; i+j < len(src); j++ {
			dst[i+j] = src[i+j] ^ ks[j]
		}
	}
}

type poly1305State struct {
	h0, h1, h2 uint64
	r0, r1     uint64
	s0, s1     uint64
}

func poly1305Init(otk *[32]byte) poly1305State {
	r0 := binary.LittleEndian.Uint64(otk[0:8]) & 0x0ffffffc0fffffff
	r1 := binary.LittleEndian.Uint64(otk[8:16]) & 0x0ffffffc0ffffffc
	s0 := binary.LittleEndian.Uint64(otk[16:24])
	s1 := binary.LittleEndian.Uint64(otk[24:32])
	return poly1305State{r0: r0, r1: r1, s0: s0, s1: s1}
}

func (p *poly1305State) block(b []byte, hibit uint64) {
	var c uint64
	h0, c := bits.Add64(p.h0, binary.LittleEndian.Uint64(b[0:8]), 0)
	h1, c := bits.Add64(p.h1, binary.LittleEndian.Uint64(b[8:16]), c)
	h2 := p.h2 + hibit + c

	// (h2*2^128 + h1*2^64 + h0) * (r1*2^64 + r0) mod (2^130 - 5)
	hi00, lo00 := bits.Mul64(h0, p.r0)
	hi01, lo01 := bits.Mul64(h0, p.r1)
	hi10, lo10 := bits.Mul64(h1, p.r0)
	hi11, lo11 := bits.Mul64(h1, p.r1)
	lo20 := h2 * p.r0
	lo21 := h2 * p.r1

	// Accumulate into t0 + t1*2^64 + t2*2^128 + t3*2^192
	t0 := lo00
	t1, c1 := bits.Add64(hi00, lo01, 0)
	t1, c2 := bits.Add64(t1, lo10, 0)
	t2, c3 := bits.Add64(hi01, hi10, c1+c2)
	t2, c4 := bits.Add64(t2, lo11, 0)
	t2, c5 := bits.Add64(t2, lo20, 0)
	t3 := hi11 + lo21 + c3 + c4 + c5

	// Partial reduction mod 2^130 - 5:
	// Shift top (t3*2^64 + t2) >> 2, multiply by 5 (since 2^130 === 5).
	p.h2 = t2 & 3
	// q = (t3*2^64 + t2) >> 2 = (t3>>2)*2^64 + ((t3<<62) | (t2>>2))
	q0 := (t3 << 62) | (t2 >> 2)
	q1 := t3 >> 2
	// Fold q + 4*q = 5*q (q + (q<<2)): note q0 + (t2 &^ 3) and q1 + t3!
	// Exact: 5*q = q + (t3*2^64 + (t2 &^ 3))
	var cc uint64
	p.h0, cc = bits.Add64(t0, q0, 0)
	p.h1, cc = bits.Add64(t1, q1, cc)
	p.h2 += cc

	p.h0, cc = bits.Add64(p.h0, t2&^uint64(3), 0)
	p.h1, cc = bits.Add64(p.h1, t3, cc)
	p.h2 += cc
}

func (p *poly1305State) updatePadded(data []byte) {
	i := 0
	for i+16 <= len(data) {
		p.block(data[i:i+16], 1)
		i += 16
	}
	if i < len(data) {
		var tmp [16]byte
		copy(tmp[:], data[i:])
		p.block(tmp[:], 1)
	}
}

func (p *poly1305State) sum(out *[16]byte) {
	// Final reduction mod 2^130 - 5
	h0, h1, h2 := p.h0, p.h1, p.h2
	// Fold h2 >> 2 * 5
	c := (h2 >> 2) * 5
	h2 &= 3
	var carry uint64
	h0, carry = bits.Add64(h0, c, 0)
	h1, carry = bits.Add64(h1, 0, carry)
	h2 += carry

	// Compute g = h + 5 - 2^130; select g if borrow == 0 (i.e. h >= 2^130 - 5)
	g0, carry := bits.Add64(h0, 5, 0)
	g1, carry := bits.Add64(h1, 0, carry)
	g2 := h2 + carry
	mask := -(g2 >> 2)
	h0 = (h0 &^ mask) | (g0 & mask)
	h1 = (h1 &^ mask) | (g1 & mask)

	// Add s mod 2^128
	h0, carry = bits.Add64(h0, p.s0, 0)
	h1, _ = bits.Add64(h1, p.s1, carry)
	binary.LittleEndian.PutUint64(out[0:8], h0)
	binary.LittleEndian.PutUint64(out[8:16], h1)
}

func poly1305Tag(otk *[32]byte, aad, ct []byte, tag *[16]byte) {
	st := poly1305Init(otk)
	st.updatePadded(aad)
	st.updatePadded(ct)
	var lens [16]byte
	binary.LittleEndian.PutUint64(lens[0:8], uint64(len(aad)))
	binary.LittleEndian.PutUint64(lens[8:16], uint64(len(ct)))
	st.block(lens[:], 1)
	st.sum(tag)
}

func (c *chacha20Poly1305) Seal(dst, nonce, plaintext, additionalData []byte) []byte {
	n := [3]uint32{
		binary.LittleEndian.Uint32(nonce[0:4]),
		binary.LittleEndian.Uint32(nonce[4:8]),
		binary.LittleEndian.Uint32(nonce[8:12]),
	}
	var block0 [64]byte
	chacha20Block(&c.key, 0, n, &block0)
	var otk [32]byte
	copy(otk[:], block0[:32])

	retLen := len(dst)
	totalLen := retLen + len(plaintext) + 16
	if cap(dst) >= totalLen {
		dst = dst[:totalLen]
	} else {
		nb := make([]byte, totalLen)
		copy(nb, dst)
		dst = nb
	}
	ct := dst[retLen : retLen+len(plaintext)]
	chacha20XOR(ct, plaintext, &c.key, 1, n)

	var tag [16]byte
	poly1305Tag(&otk, additionalData, ct, &tag)
	copy(dst[retLen+len(plaintext):], tag[:])
	return dst
}

func (c *chacha20Poly1305) Open(dst, nonce, ciphertext, additionalData []byte) ([]byte, error) {
	if len(ciphertext) < 16 {
		return nil, errAuthFailed
	}
	n := [3]uint32{
		binary.LittleEndian.Uint32(nonce[0:4]),
		binary.LittleEndian.Uint32(nonce[4:8]),
		binary.LittleEndian.Uint32(nonce[8:12]),
	}
	var block0 [64]byte
	chacha20Block(&c.key, 0, n, &block0)
	var otk [32]byte
	copy(otk[:], block0[:32])

	ctLen := len(ciphertext) - 16
	ct := ciphertext[:ctLen]
	gotTag := ciphertext[ctLen:]
	var expectTag [16]byte
	poly1305Tag(&otk, additionalData, ct, &expectTag)
	if subtle.ConstantTimeCompare(gotTag, expectTag[:]) != 1 {
		return nil, errAuthFailed
	}

	retLen := len(dst)
	totalLen := retLen + ctLen
	if cap(dst) >= totalLen {
		dst = dst[:totalLen]
	} else {
		nb := make([]byte, totalLen)
		copy(nb, dst)
		dst = nb
	}
	chacha20XOR(dst[retLen:totalLen], ct, &c.key, 1, n)
	return dst, nil
}

func main() {
	const shaSize = 32 * 1024 * 1024
	shaBuf := makePatternBytes(shaSize)

	const gcmChunkSize = 64 * 1024
	const gcmRounds = 512
	gcmPt := makePatternBytes(gcmChunkSize)
	aad := []byte("lin-crypto-bench-aad-v1")
	nonce := []byte{
		0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c,
	}
	key128 := []byte{
		0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f,
	}
	key256 := []byte{
		0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e, 0x2f,
		0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x3b, 0x3c, 0x3d, 0x3e, 0x3f,
	}

	b128, err := aes.NewCipher(key128)
	if err != nil {
		os.Exit(1)
	}
	gcm128, err := cipher.NewGCM(b128)
	if err != nil {
		os.Exit(1)
	}
	b256, err := aes.NewCipher(key256)
	if err != nil {
		os.Exit(1)
	}
	gcm256, err := cipher.NewGCM(b256)
	if err != nil {
		os.Exit(1)
	}
	chacha, err := newChaCha20Poly1305(key256)
	if err != nil {
		os.Exit(1)
	}

	t0 := time.Now()
	shaHex, shaMs, shaMbps := benchSha256(shaBuf)
	tag128, seal128Ms, open128Ms, seal128Mbps, open128Mbps, ok128 := benchAEAD(gcm128, nonce, gcmPt, aad, gcmRounds)
	tag256, seal256Ms, open256Ms, seal256Mbps, open256Mbps, ok256 := benchAEAD(gcm256, nonce, gcmPt, aad, gcmRounds)
	tagCc, sealCcMs, openCcMs, sealCcMbps, openCcMbps, okCc := benchAEAD(chacha, nonce, gcmPt, aad, gcmRounds)
	elapsedMs := time.Since(t0).Milliseconds()

	fmt.Printf("sha256_32mib ms=%d mbps=%.6f digest=%s\n", shaMs, shaMbps, shaHex)
	fmt.Printf("aes128_gcm_32mib seal_ms=%d seal_mbps=%.6f open_ms=%d open_mbps=%.6f tag=%s\n", seal128Ms, seal128Mbps, open128Ms, open128Mbps, tag128)
	fmt.Printf("aes256_gcm_32mib seal_ms=%d seal_mbps=%.6f open_ms=%d open_mbps=%.6f tag=%s\n", seal256Ms, seal256Mbps, open256Ms, open256Mbps, tag256)
	fmt.Printf("chacha20_poly1305_32mib seal_ms=%d seal_mbps=%.6f open_ms=%d open_mbps=%.6f tag=%s\n", sealCcMs, sealCcMbps, openCcMs, openCcMbps, tagCc)
	fmt.Printf("elapsed_ms=%d\n", elapsedMs)

	const (
		expectedSha    = "245e4be432961dc68bda4234abed2f922aff97629469db646108ef964b651491"
		expectedTag128 = "065f3b51cd8a0fd09d53b4221d93cbfa"
		expectedTag256 = "c4a4d20dad9e18f2ab46e1ecd0742adc"
		expectedTagCc  = "53293565f11fd3725d96832b2a9fcb88"
	)
	if shaHex != expectedSha || tag128 != expectedTag128 || tag256 != expectedTag256 ||
		tagCc != expectedTagCc || !ok128 || !ok256 || !okCc {
		os.Exit(1)
	}
}
