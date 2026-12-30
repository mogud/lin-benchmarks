// Multi-core .NET ThreadPool Scheduler Contention Benchmark
// Equivalent 3-phase workload to sched_contention.lin using .NET Task / ThreadPool
// work-stealing queues, System.Threading.Channels bounded(1), and Task.Yield().
using System;
using System.Diagnostics;
using System.Threading.Channels;
using System.Threading.Tasks;

internal static class Program
{
    private static async Task<long> BenchWorkStealFanOut(int nProcs, int waves, int batchPerProc)
    {
        long total = 0;
        var producers = new Task<long>[nProcs];
        for (int w = 0; w < waves; w++)
        {
            long waveBase = (long)w * 10000L;
            for (int p = 0; p < nProcs; p++)
            {
                long pBase = waveBase + (long)p * batchPerProc;
                producers[p] = Task.Run(async () =>
                {
                    var leaves = new Task<long>[batchPerProc];
                    for (int j = 0; j < batchPerProc; j++)
                    {
                        long seed = pBase + j;
                        leaves[j] = Task.Run(() =>
                        {
                            long x = unchecked(seed * 6364136223846793005L + 1442695040888963407L);
                            x ^= x >> 17;
                            return (x & 0xFFFFL) + 1L;
                        });
                    }
                    long sum = 0;
                    for (int j = 0; j < batchPerProc; j++)
                    {
                        sum += await leaves[j].ConfigureAwait(false);
                    }
                    return sum;
                });
            }
            for (int p = 0; p < nProcs; p++)
            {
                total += await producers[p].ConfigureAwait(false);
            }
        }
        return total;
    }

    private static async Task<long> BenchIndependentChanPingPong(int nPairs, int rounds)
    {
        var opts = new BoundedChannelOptions(1)
        {
            SingleReader = true,
            SingleWriter = true,
            FullMode = BoundedChannelFullMode.Wait,
        };
        var doneTasks = new Task<long>[nPairs];
        for (int i = 0; i < nPairs; i++)
        {
            long pairId = i;
            var req = Channel.CreateBounded<long>(opts);
            var resp = Channel.CreateBounded<long>(opts);
            var responder = Task.Run(async () =>
            {
                long acc = 0;
                for (int r = 0; r < rounds; r++)
                {
                    long v = await req.Reader.ReadAsync().ConfigureAwait(false);
                    acc += v;
                    await resp.Writer.WriteAsync(v + 1).ConfigureAwait(false);
                }
                return acc;
            });
            doneTasks[i] = Task.Run(async () =>
            {
                long sum = 0;
                for (int r = 0; r < rounds; r++)
                {
                    await req.Writer.WriteAsync(pairId + r).ConfigureAwait(false);
                    sum += await resp.Reader.ReadAsync().ConfigureAwait(false);
                }
                long rSum = await responder.ConfigureAwait(false);
                req.Writer.TryComplete();
                resp.Writer.TryComplete();
                return sum + rSum;
            });
        }
        long total = 0;
        for (int i = 0; i < nPairs; i++)
        {
            total += await doneTasks[i].ConfigureAwait(false);
        }
        return total;
    }

    private static async Task<long> BenchYieldSpawnStorm(int nWorkers, int yieldsPerCoro)
    {
        var tasks = new Task<long>[nWorkers];
        for (int i = 0; i < nWorkers; i++)
        {
            long id = i;
            tasks[i] = Task.Run(async () =>
            {
                long acc = 0;
                for (int k = 0; k < yieldsPerCoro; k++)
                {
                    await Task.Yield();
                    acc += (id + k) & 7L;
                }
                return acc;
            });
        }
        long total = 0;
        for (int i = 0; i < nWorkers; i++)
        {
            total += await tasks[i].ConfigureAwait(false);
        }
        return total;
    }

    private static async Task<int> Main()
    {
        int nProcs = Environment.ProcessorCount;
        var swAll = Stopwatch.StartNew();

        var sw0 = Stopwatch.StartNew();
        long fanSum = await BenchWorkStealFanOut(nProcs, 128, 48).ConfigureAwait(false);
        sw0.Stop();

        var sw1 = Stopwatch.StartNew();
        long ppSum = await BenchIndependentChanPingPong(nProcs, 24000).ConfigureAwait(false);
        sw1.Stop();

        var sw2 = Stopwatch.StartNew();
        long yldSum = await BenchYieldSpawnStorm(nProcs * 4, 25000).ConfigureAwait(false);
        sw2.Stop();

        swAll.Stop();
        Console.WriteLine($"procs={nProcs} worksteal_ms={sw0.ElapsedMilliseconds} sum={fanSum}");
        Console.WriteLine($"procs={nProcs} chan_pingpong_ms={sw1.ElapsedMilliseconds} sum={ppSum}");
        Console.WriteLine($"procs={nProcs} yield_storm_ms={sw2.ElapsedMilliseconds} sum={yldSum}");
        Console.WriteLine($"elapsed_ms={swAll.ElapsedMilliseconds}");

        long np = nProcs;
        long expectedPp = np * (24000L * 23999L + 24000L) + np * (np - 1L) * 24000L;
        long expectedYld = (np * 4L) * 25000L * 7L / 2L;
        return fanSum > 0 && ppSum == expectedPp && yldSum == expectedYld ? 0 : 1;
    }
}
