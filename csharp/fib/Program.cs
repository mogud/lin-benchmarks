// Recursive Fibonacci Benchmark (Fib(40) = 102334155)
// Exercises function call/return and recursion overhead.
using System.Diagnostics;
using System.Runtime.CompilerServices;

static class BenchFib
{
    [MethodImpl(MethodImplOptions.NoInlining)]
    static long BlackBox(long v) => v;

    static long Fib(long n)
    {
        if (n < 2)
        {
            return n;
        }
        return Fib(n - 1) + Fib(n - 2);
    }

    static int Main()
    {
        long n = BlackBox(40);
        long t0 = Stopwatch.GetTimestamp();
        long ans = BlackBox(Fib(n));
        long elapsedMs = (long)Stopwatch.GetElapsedTime(t0).TotalMilliseconds;

        Console.WriteLine($"fib n={n} result={ans}");
        Console.WriteLine($"elapsed_ms={elapsedMs}");
        return ans == 102334155 ? 0 : 1;
    }
}
