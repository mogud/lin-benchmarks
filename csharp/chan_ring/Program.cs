// Async Task + System.Threading.Channels Token Ring Benchmark
// 100 tasks in a ring passing a token 100,000 hops (1,000 full laps).
using System;
using System.Diagnostics;
using System.Threading.Channels;
using System.Threading.Tasks;

internal static class Program
{
    private static async Task<int> Main()
    {
        var sw = Stopwatch.StartNew();
        const int nNodes = 100;
        const long hops = 100000;

        var opts = new BoundedChannelOptions(1)
        {
            SingleReader = true,
            SingleWriter = false,
            FullMode = BoundedChannelFullMode.Wait,
        };
        var chs = new Channel<long>[nNodes];
        for (int i = 0; i < nNodes; i++)
        {
            chs[i] = Channel.CreateBounded<long>(opts);
        }

        var done = Channel.CreateBounded<long>(new BoundedChannelOptions(1)
        {
            SingleReader = true,
            SingleWriter = false,
        });

        var tasks = new Task[nNodes];
        for (int i = 0; i < nNodes; i++)
        {
            var cur = chs[i].Reader;
            var next = chs[(i + 1) % nNodes].Writer;
            var doneWriter = done.Writer;
            tasks[i] = Task.Run(async () =>
            {
                while (await cur.WaitToReadAsync().ConfigureAwait(false))
                {
                    while (cur.TryRead(out long v))
                    {
                        if (v <= 0)
                        {
                            await doneWriter.WriteAsync(0).ConfigureAwait(false);
                            return;
                        }
                        await next.WriteAsync(v - 1).ConfigureAwait(false);
                    }
                }
            });
        }

        await chs[0].Writer.WriteAsync(hops).ConfigureAwait(false);
        long fin = await done.Reader.ReadAsync().ConfigureAwait(false);
        for (int i = 0; i < nNodes; i++)
        {
            chs[i].Writer.TryComplete();
        }
        await Task.WhenAll(tasks).ConfigureAwait(false);
        sw.Stop();

        Console.WriteLine($"ring nodes={nNodes} hops={hops} final={fin}");
        Console.WriteLine($"elapsed_ms={sw.ElapsedMilliseconds}");
        return fin == 0 ? 0 : 1;
    }
}
