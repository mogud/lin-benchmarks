// Benchmarks Game: binary-trees (depth = 16)
// Exercises small-object GC allocation and concurrent/generational GC marking & sweeping.
using System.Diagnostics;

sealed class Node
{
    public Node? Left;
    public Node? Right;

    public Node(Node? left, Node? right)
    {
        Left = left;
        Right = right;
    }
}

static class BenchBinaryTrees
{
    static Node MakeTree(int depth)
    {
        if (depth <= 0)
        {
            return new Node(null, null);
        }
        return new Node(MakeTree(depth - 1), MakeTree(depth - 1));
    }

    static long CheckTree(Node n)
    {
        long l = n.Left != null ? CheckTree(n.Left) : 0;
        long r = n.Right != null ? CheckTree(n.Right) : 0;
        return 1 + l + r;
    }

    static int Main()
    {
        long t0 = Stopwatch.GetTimestamp();
        const int minDepth = 4;
        const int maxDepth = 16;
        const int stretchDepth = maxDepth + 1;

        long stretchCheck = CheckTree(MakeTree(stretchDepth));
        Console.WriteLine($"stretch tree of depth {stretchDepth}\t check: {stretchCheck}");

        Node longLived = MakeTree(maxDepth);

        for (int depth = minDepth; depth <= maxDepth; depth += 2)
        {
            int iterations = 1 << (maxDepth - depth + minDepth);
            long check = 0;
            for (int i = 0; i < iterations; i++)
            {
                check += CheckTree(MakeTree(depth));
            }
            Console.WriteLine($"{iterations}\t trees of depth {depth}\t check: {check}");
        }

        long longCheck = CheckTree(longLived);
        long ms = (long)Stopwatch.GetElapsedTime(t0).TotalMilliseconds;
        Console.WriteLine($"long lived tree of depth {maxDepth}\t check: {longCheck}");
        Console.WriteLine($"elapsed_ms={ms}");
        return (stretchCheck == 262143 && longCheck == 131071) ? 0 : 1;
    }
}
