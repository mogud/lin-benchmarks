// Cryptography Throughput Benchmark (.NET 10 System.Security.Cryptography)
// Exercises SHA-256 32 MiB hashing, AES-128/256-GCM Seal/Open (32 MiB),
// and ChaCha20-Poly1305 Seal/Open (32 MiB).
using System;
using System.Diagnostics;
using System.Globalization;
using System.Security.Cryptography;

internal static class Program
{
    private static byte[] MakePatternBytes(int n)
    {
        var buf = new byte[n];
        for (int i = 0; i < n; i++)
        {
            buf[i] = (byte)((i * 131 + 17) & 0xFF);
        }
        return buf;
    }

    private static string HexLower(ReadOnlySpan<byte> data)
    {
        return Convert.ToHexStringLower(data);
    }

    private static (string DigestHex, long Ms, double Mbps) BenchSha256(byte[] buf)
    {
        Span<byte> digest = stackalloc byte[32];
        var sw = Stopwatch.StartNew();
        SHA256.HashData(buf, digest);
        sw.Stop();
        double secs = sw.Elapsed.TotalSeconds > 0 ? sw.Elapsed.TotalSeconds : 0.000001;
        double mbps = buf.Length / (1024.0 * 1024.0) / secs;
        return (HexLower(digest), sw.ElapsedMilliseconds, mbps);
    }

    private static (string TagHex, long SealMs, long OpenMs, double SealMbps, double OpenMbps, bool Ok) BenchAesGcm(
        AesGcm gcm, byte[] nonce, byte[] pt, byte[] aad, int rounds)
    {
        var ciphertext = new byte[pt.Length];
        var tag = new byte[16];
        var opened = new byte[pt.Length];

        var swSeal = Stopwatch.StartNew();
        for (int r = 0; r < rounds; r++)
        {
            gcm.Encrypt(nonce, pt, ciphertext, tag, aad);
        }
        swSeal.Stop();

        string tagHex = HexLower(tag);

        var swOpen = Stopwatch.StartNew();
        for (int r = 0; r < rounds; r++)
        {
            gcm.Decrypt(nonce, ciphertext, tag, opened, aad);
        }
        swOpen.Stop();

        bool ok = opened.Length == pt.Length && opened[0] == pt[0] && opened[pt.Length - 1] == pt[pt.Length - 1];
        double totalBytes = (double)pt.Length * rounds;
        double sealSecs = swSeal.Elapsed.TotalSeconds > 0 ? swSeal.Elapsed.TotalSeconds : 0.000001;
        double openSecs = swOpen.Elapsed.TotalSeconds > 0 ? swOpen.Elapsed.TotalSeconds : 0.000001;
        return (
            tagHex,
            swSeal.ElapsedMilliseconds,
            swOpen.ElapsedMilliseconds,
            totalBytes / (1024.0 * 1024.0) / sealSecs,
            totalBytes / (1024.0 * 1024.0) / openSecs,
            ok
        );
    }

    private static (string TagHex, long SealMs, long OpenMs, double SealMbps, double OpenMbps, bool Ok) BenchChaCha(
        ChaCha20Poly1305 aead, byte[] nonce, byte[] pt, byte[] aad, int rounds)
    {
        var ciphertext = new byte[pt.Length];
        var tag = new byte[16];
        var opened = new byte[pt.Length];

        var swSeal = Stopwatch.StartNew();
        for (int r = 0; r < rounds; r++)
        {
            aead.Encrypt(nonce, pt, ciphertext, tag, aad);
        }
        swSeal.Stop();

        string tagHex = HexLower(tag);

        var swOpen = Stopwatch.StartNew();
        for (int r = 0; r < rounds; r++)
        {
            aead.Decrypt(nonce, ciphertext, tag, opened, aad);
        }
        swOpen.Stop();

        bool ok = opened.Length == pt.Length && opened[0] == pt[0] && opened[pt.Length - 1] == pt[pt.Length - 1];
        double totalBytes = (double)pt.Length * rounds;
        double sealSecs = swSeal.Elapsed.TotalSeconds > 0 ? swSeal.Elapsed.TotalSeconds : 0.000001;
        double openSecs = swOpen.Elapsed.TotalSeconds > 0 ? swOpen.Elapsed.TotalSeconds : 0.000001;
        return (
            tagHex,
            swSeal.ElapsedMilliseconds,
            swOpen.ElapsedMilliseconds,
            totalBytes / (1024.0 * 1024.0) / sealSecs,
            totalBytes / (1024.0 * 1024.0) / openSecs,
            ok
        );
    }

    private static int Main()
    {
        const int shaSize = 32 * 1024 * 1024;
        byte[] shaBuf = MakePatternBytes(shaSize);

        const int gcmChunkSize = 64 * 1024;
        const int gcmRounds = 512;
        byte[] gcmPt = MakePatternBytes(gcmChunkSize);
        byte[] aad = "lin-crypto-bench-aad-v1"u8.ToArray();
        byte[] nonce = [0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c];
        byte[] key128 = [
            0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17,
            0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f,
        ];
        byte[] key256 = [
            0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27,
            0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2e, 0x2f,
            0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37,
            0x38, 0x39, 0x3a, 0x3b, 0x3c, 0x3d, 0x3e, 0x3f,
        ];

        using var gcm128 = new AesGcm(key128, 16);
        using var gcm256 = new AesGcm(key256, 16);
        using var chacha = new ChaCha20Poly1305(key256);

        var sw = Stopwatch.StartNew();
        var (shaHex, shaMs, shaMbps) = BenchSha256(shaBuf);
        var (tag128, seal128Ms, open128Ms, seal128Mbps, open128Mbps, ok128) = BenchAesGcm(gcm128, nonce, gcmPt, aad, gcmRounds);
        var (tag256, seal256Ms, open256Ms, seal256Mbps, open256Mbps, ok256) = BenchAesGcm(gcm256, nonce, gcmPt, aad, gcmRounds);
        var (tagCc, sealCcMs, openCcMs, sealCcMbps, openCcMbps, okCc) = BenchChaCha(chacha, nonce, gcmPt, aad, gcmRounds);
        sw.Stop();

        Console.WriteLine(string.Create(CultureInfo.InvariantCulture, $"sha256_32mib ms={shaMs} mbps={shaMbps:F2} digest={shaHex}"));
        Console.WriteLine(string.Create(CultureInfo.InvariantCulture, $"aes128_gcm_32mib seal_ms={seal128Ms} seal_mbps={seal128Mbps:F2} open_ms={open128Ms} open_mbps={open128Mbps:F2} tag={tag128}"));
        Console.WriteLine(string.Create(CultureInfo.InvariantCulture, $"aes256_gcm_32mib seal_ms={seal256Ms} seal_mbps={seal256Mbps:F2} open_ms={open256Ms} open_mbps={open256Mbps:F2} tag={tag256}"));
        Console.WriteLine(string.Create(CultureInfo.InvariantCulture, $"chacha20_poly1305_32mib seal_ms={sealCcMs} seal_mbps={sealCcMbps:F2} open_ms={openCcMs} open_mbps={openCcMbps:F2} tag={tagCc}"));
        Console.WriteLine($"elapsed_ms={sw.ElapsedMilliseconds}");

        const string expectedSha = "245e4be432961dc68bda4234abed2f922aff97629469db646108ef964b651491";
        const string expectedTag128 = "065f3b51cd8a0fd09d53b4221d93cbfa";
        const string expectedTag256 = "c4a4d20dad9e18f2ab46e1ecd0742adc";
        const string expectedTagCc = "53293565f11fd3725d96832b2a9fcb88";
        return shaHex == expectedSha && tag128 == expectedTag128 &&
               tag256 == expectedTag256 && tagCc == expectedTagCc &&
               ok128 && ok256 && okCc ? 0 : 1;
    }
}
