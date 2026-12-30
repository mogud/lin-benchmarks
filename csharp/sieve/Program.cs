// Sieve of Eratosthenes Benchmark (N = 2,000,000)
// Exercises tight integer loops and byte array indexing.
using System.Diagnostics;

static class BenchSieve
{
    static (long Count, long Sum) RunSieve(int n)
    {
        byte[] isComp = new byte[n + 1];
        for (int p = 2; (long)p * p <= n; p++)
        {
            if (isComp[p] == 0)
            {
                for (int j = p * p; j <= n; j += p)
                {
                    isComp[j] = 1;
                }
            }
        }
        long count = 0;
        long sum = 0;
        for (int i = 2; i <= n; i++)
        {
            if (isComp[i] == 0)
            {
                count++;
                sum += i;
            }
        }
        return (count, sum);
    }

    static int Main()
    {
        long t0 = Stopwatch.GetTimestamp();
        var (count, sum) = RunSieve(2000000);
        long elapsedMs = (long)Stopwatch.GetElapsedTime(t0).TotalMilliseconds;

        Console.WriteLine($"sieve n=2000000 primes={count} sum={sum}");
        Console.WriteLine($"elapsed_ms={elapsedMs}");
        return (count == 148933 && sum == 142913828922L) ? 0 : 1;
    }
}
