// Sequential File I/O Benchmark (64 MiB write + 64 MiB read with byte checksum verification)
// Exercises sequential 64 KiB write/read throughput in temp directory with guaranteed cleanup.
using System.Diagnostics;

static class BenchFileIo
{
    const int ChunkSize = 65536;
    const int NumChunks = 1024;
    const long TotalBytes = (long)ChunkSize * NumChunks;
    const long ExpectedChecksum = 8556445696L;

    static long SumBytes(ReadOnlySpan<byte> data)
    {
        long sum = 0;
        for (int i = 0; i < data.Length; i++)
        {
            sum += data[i];
        }
        return sum;
    }

    static (long TotalWritten, long Checksum) WriteBenchFile(string filePath)
    {
        using var fs = new FileStream(filePath, FileMode.Create, FileAccess.Write, FileShare.None, bufferSize: 0);
        byte[] buf = new byte[ChunkSize];
        long baseSum = 0;
        for (int j = 0; j < ChunkSize; j++)
        {
            byte b = (byte)((j * 31 + 17) & 255);
            buf[j] = b;
            baseSum += b;
        }
        long baseHead = buf[0] + buf[1];

        long totalWritten = 0;
        long checksum = 0;
        for (int c = 0; c < NumChunks; c++)
        {
            byte b0 = (byte)(c & 255);
            byte b1 = (byte)((c >> 8) & 255);
            buf[0] = b0;
            buf[1] = b1;
            fs.Write(buf, 0, ChunkSize);
            totalWritten += ChunkSize;
            checksum += baseSum - baseHead + b0 + b1;
        }
        return (totalWritten, checksum);
    }

    static (long TotalRead, long Checksum) ReadBenchFile(string filePath)
    {
        using var fs = new FileStream(filePath, FileMode.Open, FileAccess.Read, FileShare.Read, bufferSize: 0);
        byte[] buf = new byte[ChunkSize];
        long totalRead = 0;
        long checksum = 0;
        while (true)
        {
            int n = fs.Read(buf, 0, ChunkSize);
            if (n == 0)
            {
                break;
            }
            totalRead += n;
            checksum += SumBytes(buf.AsSpan(0, n));
        }
        return (totalRead, checksum);
    }

    static int Main()
    {
        string filePath = Path.Combine(Path.GetTempPath(), $"cs_bench_file_io_{Stopwatch.GetTimestamp()}.bin");
        try
        {
            long tTotal0 = Stopwatch.GetTimestamp();
            long tWrite0 = Stopwatch.GetTimestamp();
            var (totalWritten, writeChecksum) = WriteBenchFile(filePath);
            long writeMs = (long)Stopwatch.GetElapsedTime(tWrite0).TotalMilliseconds;

            long tRead0 = Stopwatch.GetTimestamp();
            var (totalRead, readChecksum) = ReadBenchFile(filePath);
            long readMs = (long)Stopwatch.GetElapsedTime(tRead0).TotalMilliseconds;
            long elapsedMs = (long)Stopwatch.GetElapsedTime(tTotal0).TotalMilliseconds;

            Console.WriteLine($"file_io bytes={totalRead} write_ms={writeMs} read_ms={readMs} write_checksum={writeChecksum} read_checksum={readChecksum}");
            Console.WriteLine($"elapsed_ms={elapsedMs}");

            return (totalWritten == TotalBytes && totalRead == TotalBytes &&
                    writeChecksum == ExpectedChecksum && readChecksum == writeChecksum) ? 0 : 1;
        }
        finally
        {
            try
            {
                if (File.Exists(filePath))
                {
                    File.Delete(filePath);
                }
            }
            catch
            {
            }
        }
    }
}
