// Benchmarks Game: fannkuch-redux (N = 10)
// Exercises tight integer loops, array indexing, and branch codegen.
using System;
using System.Diagnostics;
using System.Runtime.CompilerServices;

internal static class Program
{
    [MethodImpl(MethodImplOptions.NoInlining)]
    private static (long Checksum, long MaxFlips) Fannkuch(int n)
    {
        Span<int> perm = stackalloc int[16];
        Span<int> perm1 = stackalloc int[16];
        Span<int> count = stackalloc int[16];
        for (int i = 0; i < n; i++)
        {
            perm1[i] = i;
        }
        long maxFlips = 0;
        long checksum = 0;
        long permCount = 0;
        int r = n;

        while (true)
        {
            while (r != 1)
            {
                count[r - 1] = r;
                r--;
            }
            for (int i = 0; i < n; i++)
            {
                perm[i] = perm1[i];
            }
            long flips = 0;
            int k = perm[0];
            while (k != 0)
            {
                int k2 = (k + 1) >> 1;
                for (int i = 0; i < k2; i++)
                {
                    int tmp = perm[i];
                    perm[i] = perm[k - i];
                    perm[k - i] = tmp;
                }
                flips++;
                k = perm[0];
            }
            if (flips > maxFlips)
            {
                maxFlips = flips;
            }
            if ((permCount & 1) == 0)
            {
                checksum += flips;
            }
            else
            {
                checksum -= flips;
            }

            while (true)
            {
                if (r == n)
                {
                    return (checksum, maxFlips);
                }
                int perm0 = perm1[0];
                for (int i = 0; i < r; i++)
                {
                    perm1[i] = perm1[i + 1];
                }
                perm1[r] = perm0;
                count[r]--;
                if (count[r] > 0)
                {
                    break;
                }
                r++;
            }
            permCount++;
        }
    }

    private static int Main(string[] args)
    {
        int n = args.Length > 999999 ? 11 : 10;
        var sw = Stopwatch.StartNew();
        var (checksum, maxFlips) = Fannkuch(n);
        sw.Stop();
        Console.WriteLine($"checksum={checksum} max_flips={maxFlips}");
        Console.WriteLine($"elapsed_ms={sw.ElapsedMilliseconds}");
        return checksum == 73196 && maxFlips == 38 ? 0 : 1;
    }
}
