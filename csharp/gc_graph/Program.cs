// Live Heap Graph + Temporary Churn Benchmark (200,000 live nodes + 500,000 temporary objects)
// Exercises GC pointer-graph tracing over a large live set under allocation pressure.
using System.Diagnostics;

sealed class GraphNode
{
    public long Id;
    public long Weight;
    public GraphNode? Next;
    public GraphNode? Cross;

    public GraphNode(long id, long weight)
    {
        Id = id;
        Weight = weight;
    }
}

sealed class TempObj
{
    public long A;
    public long B;
    public long C;
    public long D;

    public TempObj(long a, long b, long c, long d)
    {
        A = a;
        B = b;
        C = c;
        D = d;
    }
}

static class BenchGcGraph
{
    const int LiveNodes = 200000;
    const long TempCount = 500000;
    const int RingSize = 64;
    const long ExpectedGraphChecksum = 307162080L;
    const long ExpectedTempChecksum = 125447649056L;

    static GraphNode[] BuildLiveGraph(int n)
    {
        var nodes = new GraphNode[n];
        for (int i = 0; i < n; i++)
        {
            nodes[i] = new GraphNode(i, (i & 1023) + 1);
        }
        for (int i = 0; i < n; i++)
        {
            int nextIdx = (i + 1) % n;
            int crossIdx = (int)(((long)i * 131 + 17) % n);
            nodes[i].Next = nodes[nextIdx];
            nodes[i].Cross = nodes[crossIdx];
        }
        return nodes;
    }

    static long RunTempChurn(GraphNode[] nodes, long tempCount)
    {
        int n = nodes.Length;
        var ring = new TempObj?[RingSize];
        long checksum = 0;
        for (long i = 0; i < tempCount; i++)
        {
            var liveNode = nodes[i % n];
            var tmp = new TempObj(
                i,
                liveNode.Weight,
                (i & 255) + 1,
                (i * 5 + 3) & 511
            );
            int slot = (int)(i & 63);
            var prev = ring[slot];
            if (prev != null)
            {
                checksum += prev.A + prev.B + prev.C + prev.D;
            }
            ring[slot] = tmp;
        }

        for (int s = 0; s < RingSize; s++)
        {
            var rem = ring[s];
            if (rem != null)
            {
                checksum += rem.A + rem.B + rem.C + rem.D;
            }
        }
        return checksum;
    }

    static (long Checksum, long Errors) VerifyGraph(GraphNode[] nodes)
    {
        int n = nodes.Length;
        long checksum = 0;
        long errors = 0;
        for (int i = 0; i < n; i++)
        {
            var cur = nodes[i];
            if (cur.Id != i)
            {
                errors++;
            }
            int expectedNext = (i + 1) % n;
            int expectedCross = (int)(((long)i * 131 + 17) % n);
            long nextWeight = 0;
            if (cur.Next != null)
            {
                if (cur.Next.Id != expectedNext)
                {
                    errors++;
                }
                nextWeight = cur.Next.Weight;
            }
            else
            {
                errors++;
            }
            long crossWeight = 0;
            if (cur.Cross != null)
            {
                if (cur.Cross.Id != expectedCross)
                {
                    errors++;
                }
                crossWeight = cur.Cross.Weight;
            }
            else
            {
                errors++;
            }
            checksum += cur.Weight + nextWeight + crossWeight;
        }
        return (checksum, errors);
    }

    static int Main()
    {
        long t0 = Stopwatch.GetTimestamp();
        var nodes = BuildLiveGraph(LiveNodes);
        long tempChecksum = RunTempChurn(nodes, TempCount);
        var (graphChecksum, edgeErrors) = VerifyGraph(nodes);
        long elapsedMs = (long)Stopwatch.GetElapsedTime(t0).TotalMilliseconds;

        Console.WriteLine($"gc_graph live={LiveNodes} temp={TempCount} graph_checksum={graphChecksum} temp_checksum={tempChecksum} errors={edgeErrors}");
        Console.WriteLine($"elapsed_ms={elapsedMs}");
        return (graphChecksum == ExpectedGraphChecksum && tempChecksum == ExpectedTempChecksum && edgeErrors == 0) ? 0 : 1;
    }
}
