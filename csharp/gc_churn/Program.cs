// Short-Lived Heap Allocation Churn Benchmark (2,000,000 heap objects)
// Exercises GC allocation throughput and young/sweep reclamation via a 64-slot ring.
using System.Diagnostics;

sealed class ChurnObj
{
    public long Id;
    public long Tag;
    public long X;
    public long Y;

    public ChurnObj(long id, long tag, long x, long y)
    {
        Id = id;
        Tag = tag;
        X = x;
        Y = y;
    }
}

static class BenchGcChurn
{
    const long ChurnCount = 2000000;
    const int RingSize = 64;
    const long ExpectedChecksum = 2001789982848L;

    static long RunChurn(long count)
    {
        var ring = new ChurnObj?[RingSize];
        long checksum = 0;
        for (long i = 0; i < count; i++)
        {
            var obj = new ChurnObj(
                i,
                (i & 255) + 1,
                (i * 7 + 13) & 1023,
                (i * 11 + 5) & 511
            );
            int slot = (int)(i & 63);
            var prev = ring[slot];
            if (prev != null)
            {
                checksum += prev.Id + prev.Tag + prev.X + prev.Y;
            }
            ring[slot] = obj;
        }

        for (int s = 0; s < RingSize; s++)
        {
            var rem = ring[s];
            if (rem != null)
            {
                checksum += rem.Id + rem.Tag + rem.X + rem.Y;
            }
        }
        return checksum;
    }

    static int Main()
    {
        long t0 = Stopwatch.GetTimestamp();
        long checksum = RunChurn(ChurnCount);
        long elapsedMs = (long)Stopwatch.GetElapsedTime(t0).TotalMilliseconds;

        Console.WriteLine($"gc_churn count={ChurnCount} ring={RingSize} checksum={checksum}");
        Console.WriteLine($"elapsed_ms={elapsedMs}");
        return checksum == ExpectedChecksum ? 0 : 1;
    }
}
