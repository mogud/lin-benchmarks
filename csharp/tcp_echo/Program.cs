// Loopback TCP Echo Benchmark (127.0.0.1:0, 20,000 x 1 KiB round-trips)
// Exercises TcpListener/TcpClient loopback sockets with TCP_NODELAY.
using System.Diagnostics;
using System.Net;
using System.Net.Sockets;

static class BenchTcpEcho
{
    const int Messages = 20000;
    const int MsgSize = 1024;
    const long TotalBytes = (long)Messages * MsgSize;
    const long ExpectedChecksum = 2613977680L;

    static long SumBytes(ReadOnlySpan<byte> data)
    {
        long sum = 0;
        for (int i = 0; i < data.Length; i++)
        {
            sum += data[i];
        }
        return sum;
    }

    static long RunEchoServer(TcpListener listener)
    {
        using TcpClient conn = listener.AcceptTcpClient();
        conn.NoDelay = true;
        using NetworkStream stream = conn.GetStream();
        byte[] buf = new byte[4096];
        long echoed = 0;
        while (true)
        {
            int n = stream.Read(buf, 0, buf.Length);
            if (n == 0)
            {
                break;
            }
            stream.Write(buf, 0, n);
            echoed += n;
        }
        return echoed;
    }

    static int Main()
    {
        var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        int port = ((IPEndPoint)listener.LocalEndpoint).Port;

        Task<long> serverTask = Task.Run(() => RunEchoServer(listener));

        long totalBytes = 0;
        long sendSum = 0;
        long recvSum = 0;
        long headerErrors = 0;
        long elapsedMs;
        long msgPerSec;

        try
        {
            using var client = new TcpClient();
            client.Connect(IPAddress.Loopback, port);
            client.NoDelay = true;
            using NetworkStream stream = client.GetStream();

            byte[] sendBuf = new byte[MsgSize];
            long baseSum = 0;
            for (int j = 0; j < MsgSize; j++)
            {
                byte b = (byte)((j * 13 + 7) & 255);
                sendBuf[j] = b;
                baseSum += b;
            }
            long baseHead = sendBuf[0] + sendBuf[1];
            byte[] recvBuf = new byte[MsgSize];

            long t0 = Stopwatch.GetTimestamp();
            for (int i = 0; i < Messages; i++)
            {
                byte b0 = (byte)(i & 255);
                byte b1 = (byte)((i >> 8) & 255);
                sendBuf[0] = b0;
                sendBuf[1] = b1;
                sendSum += baseSum - baseHead + b0 + b1;

                stream.Write(sendBuf, 0, MsgSize);
                stream.ReadExactly(recvBuf, 0, MsgSize);

                if (recvBuf[0] != b0 || recvBuf[1] != b1)
                {
                    headerErrors++;
                }
                totalBytes += MsgSize;
                recvSum += SumBytes(recvBuf);
            }

            TimeSpan elapsed = Stopwatch.GetElapsedTime(t0);
            elapsedMs = (long)elapsed.TotalMilliseconds;
            msgPerSec = elapsed.TotalSeconds > 0 ? (long)(Messages / elapsed.TotalSeconds) : 0;
        }
        finally
        {
            listener.Stop();
        }

        long serverBytes = serverTask.GetAwaiter().GetResult();

        Console.WriteLine($"tcp_echo messages={Messages} msg_bytes={MsgSize} total_bytes={totalBytes} server_bytes={serverBytes} checksum={recvSum} msg_per_sec={msgPerSec}");
        Console.WriteLine($"elapsed_ms={elapsedMs}");

        return (totalBytes == TotalBytes && serverBytes == TotalBytes &&
                sendSum == ExpectedChecksum && recvSum == ExpectedChecksum && headerErrors == 0) ? 0 : 1;
    }
}
