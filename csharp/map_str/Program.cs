// Dictionary<string, long> & String Benchmark
// Exercises bulk insert/lookup, short-key lookup, integer-to-string formatting,
// short string concatenation, and StringBuilder throughput.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Text;

internal static class Program
{
    private static (long Sum, long MissCount, long Ms) BenchMapBulk(int n, int misses)
    {
        var sw = Stopwatch.StartNew();
        var m = new Dictionary<string, long>();
        for (int i = 0; i < n; i++)
        {
            string k = "k_" + i.ToString();
            m[k] = (long)i * 3L + 1L;
        }
        long sum = 0;
        for (int i = 0; i < n; i++)
        {
            string k = "k_" + i.ToString();
            if (m.TryGetValue(k, out long v))
            {
                sum += v;
            }
        }
        long missCount = 0;
        for (int i = 0; i < misses; i++)
        {
            string k = "m_" + i.ToString();
            if (!m.ContainsKey(k))
            {
                missCount++;
            }
        }
        sw.Stop();
        return (sum, missCount, sw.ElapsedMilliseconds);
    }

    private static (long Sum, long Ms) BenchShortKeyLookup(int iters)
    {
        var keys = new string[64];
        var m = new Dictionary<string, long>(128);
        for (int i = 0; i < 64; i++)
        {
            string k = "s" + i.ToString();
            keys[i] = k;
            m[k] = i;
        }
        var sw = Stopwatch.StartNew();
        long sum = 0;
        for (int i = 0; i < iters; i++)
        {
            if (m.TryGetValue(keys[i & 63], out long v))
            {
                sum += v;
            }
        }
        sw.Stop();
        return (sum, sw.ElapsedMilliseconds);
    }

    private static (long ConcatLen, long SbChecksum, long Ms) BenchStringBuild(int concatIters, int sbBatches)
    {
        var sw = Stopwatch.StartNew();
        long concatLen = 0;
        for (int i = 0; i < concatIters; i++)
        {
            string s = "id=" + i.ToString() + ":ok";
            concatLen += s.Length;
        }

        long sbChecksum = 0;
        for (int b = 0; b < sbBatches; b++)
        {
            var sb = new StringBuilder(1024);
            for (int j = 0; j < 50; j++)
            {
                sb.Append('k');
                sb.Append(j);
                sb.Append('=');
                sb.Append((long)j * 2L + b);
                sb.Append(';');
            }
            string built = sb.ToString();
            sbChecksum += built.Length + built[0] + built[built.Length - 1];
        }
        sw.Stop();
        return (concatLen, sbChecksum, sw.ElapsedMilliseconds);
    }

    private static int Main()
    {
        var sw = Stopwatch.StartNew();
        const int nBulk = 200000;
        const int nMiss = 50000;
        const int nShort = 500000;
        const int nConcat = 100000;
        const int nSb = 2000;

        var (bulkSum, missCount, bulkMs) = BenchMapBulk(nBulk, nMiss);
        var (shortSum, shortMs) = BenchShortKeyLookup(nShort);
        var (concatLen, sbChecksum, strMs) = BenchStringBuild(nConcat, nSb);
        sw.Stop();

        const long expectedBulkSum = 59999900000L;
        const long expectedShortSum = 15749488L;
        const long expectedConcatLen = 1088890L;
        long checksum = bulkSum ^ (missCount * 131L) ^ (shortSum * 17L) ^ (concatLen * 31L) ^ sbChecksum;

        Console.WriteLine($"map_str bulk_ms={bulkMs} short_ms={shortMs} str_ms={strMs} checksum={checksum}");
        Console.WriteLine($"elapsed_ms={sw.ElapsedMilliseconds}");

        return bulkSum == expectedBulkSum && missCount == nMiss &&
               shortSum == expectedShortSum && concatLen == expectedConcatLen &&
               sbChecksum > 0 ? 0 : 1;
    }
}
