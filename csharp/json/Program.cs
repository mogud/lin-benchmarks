// JSON Parser & Serializer Benchmark (System.Text.Json AOT reflection-free JsonDocument + Utf8JsonWriter)
// Exercises large JSON parse/stringify, escape-heavy string parsing,
// and <16B short-key small-object parsing.
using System;
using System.Buffers;
using System.Diagnostics;
using System.Text;
using System.Text.Json;

internal static class Program
{
    private static byte[] BuildGiantJson(int records)
    {
        var sb = new StringBuilder(records * 128);
        sb.Append('[');
        for (int i = 0; i < records; i++)
        {
            if (i > 0)
            {
                sb.Append(',');
            }
            sb.Append("{\"id\":");
            sb.Append(i);
            sb.Append(",\"name\":\"user_");
            sb.Append(i);
            sb.Append("\",\"active\":");
            sb.Append((i & 1) == 0 ? "true" : "false");
            sb.Append(",\"score\":");
            sb.Append((long)i * 3L + 7L);
            sb.Append(",\"tags\":[\"t0\",\"t1\",\"t2\"],\"meta\":{\"region\":\"us-east\",\"tier\":");
            sb.Append(i & 3);
            sb.Append("}}");
        }
        sb.Append(']');
        return Encoding.UTF8.GetBytes(sb.ToString());
    }

    private static byte[] BuildEscapedJson(int records)
    {
        var sb = new StringBuilder(records * 128);
        sb.Append('[');
        for (int i = 0; i < records; i++)
        {
            if (i > 0)
            {
                sb.Append(',');
            }
            sb.Append("{\"k\":");
            sb.Append(i);
            sb.Append(",\"msg\":\"line1\\n\\t\\\"quoted\\\"\\\\slash\\/path\\u4e16\\u754c\\u001f_");
            sb.Append(i);
            sb.Append("\"}");
        }
        sb.Append(']');
        return Encoding.UTF8.GetBytes(sb.ToString());
    }

    private static byte[] BuildShortKeyBatch(int records)
    {
        var sb = new StringBuilder(records * 64);
        sb.Append('[');
        for (int i = 0; i < records; i++)
        {
            if (i > 0)
            {
                sb.Append(',');
            }
            sb.Append("{\"id\":");
            sb.Append(i);
            sb.Append(",\"x\":");
            sb.Append((long)i * 2L);
            sb.Append(",\"y\":");
            sb.Append((long)i * 3L);
            sb.Append(",\"ok\":true,\"t\":\"ab\"}");
        }
        sb.Append(']');
        return Encoding.UTF8.GetBytes(sb.ToString());
    }

    private static (long ParsedCount, long OutLenSum, long ParseMs, long StringifyMs) BenchParseAndStringifyGiant(
        byte[] giantJson, int rounds)
    {
        long parsedCount = 0;
        JsonDocument? lastDoc = null;
        var swParse = Stopwatch.StartNew();
        for (int r = 0; r < rounds; r++)
        {
            lastDoc?.Dispose();
            lastDoc = JsonDocument.Parse(giantJson);
            parsedCount += lastDoc.RootElement.GetArrayLength();
        }
        swParse.Stop();

        long outLenSum = 0;
        var buf = new ArrayBufferWriter<byte>(giantJson.Length + 64);
        var swStr = Stopwatch.StartNew();
        for (int r = 0; r < rounds; r++)
        {
            buf.Clear();
            using (var writer = new Utf8JsonWriter(buf))
            {
                lastDoc!.WriteTo(writer);
            }
            outLenSum += buf.WrittenCount;
        }
        swStr.Stop();
        lastDoc?.Dispose();
        return (parsedCount, outLenSum, swParse.ElapsedMilliseconds, swStr.ElapsedMilliseconds);
    }

    private static (long MsgLenSum, long Ms) BenchParseEscaped(byte[] escJson, int rounds)
    {
        var sw = Stopwatch.StartNew();
        long msgLenSum = 0;
        for (int r = 0; r < rounds; r++)
        {
            using var doc = JsonDocument.Parse(escJson);
            foreach (var item in doc.RootElement.EnumerateArray())
            {
                if (item.TryGetProperty("msg"u8, out var msgProp))
                {
                    string? s = msgProp.GetString();
                    if (s is not null)
                    {
                        msgLenSum += Encoding.UTF8.GetByteCount(s);
                    }
                }
            }
        }
        sw.Stop();
        return (msgLenSum, sw.ElapsedMilliseconds);
    }

    private static (long Sum, long Ms) BenchShortKeyObjects(byte[] batchJson, int singleRounds)
    {
        byte[][] smallSamples =
        [
            "{\"id\":1,\"x\":2,\"y\":3,\"ok\":true,\"t\":\"a\"}"u8.ToArray(),
            "{\"id\":2,\"x\":4,\"y\":6,\"ok\":false,\"t\":\"bc\"}"u8.ToArray(),
            "{\"id\":3,\"x\":6,\"y\":9,\"ok\":true,\"t\":\"def\"}"u8.ToArray(),
            "{\"id\":4,\"x\":8,\"y\":12,\"ok\":false,\"t\":\"gh\"}"u8.ToArray(),
        ];
        var sw = Stopwatch.StartNew();
        long sum = 0;
        using (var arrDoc = JsonDocument.Parse(batchJson))
        {
            foreach (var obj in arrDoc.RootElement.EnumerateArray())
            {
                if (obj.TryGetProperty("x"u8, out var xp))
                {
                    sum += xp.GetInt64();
                }
                if (obj.TryGetProperty("y"u8, out var yp))
                {
                    sum += yp.GetInt64();
                }
            }
        }
        for (int r = 0; r < singleRounds; r++)
        {
            using var objDoc = JsonDocument.Parse(smallSamples[r & 3]);
            var root = objDoc.RootElement;
            if (root.TryGetProperty("id"u8, out var idp))
            {
                sum += idp.GetInt64();
            }
            if (root.TryGetProperty("x"u8, out var xp))
            {
                sum += xp.GetInt64();
            }
        }
        sw.Stop();
        return (sum, sw.ElapsedMilliseconds);
    }

    private static int Main()
    {
        byte[] giantJson = BuildGiantJson(2000);
        byte[] escJson = BuildEscapedJson(2000);
        byte[] shortBatchJson = BuildShortKeyBatch(10000);

        var sw = Stopwatch.StartNew();
        var (giantCount, giantOutLen, parseGiantMs, stringifyGiantMs) = BenchParseAndStringifyGiant(giantJson, 5);
        var (escLenSum, parseEscMs) = BenchParseEscaped(escJson, 5);
        var (shortSum, shortKeysMs) = BenchShortKeyObjects(shortBatchJson, 20000);
        sw.Stop();

        long checksum = giantCount ^ giantOutLen ^ (escLenSum * 13L) ^ (shortSum * 7L);
        Console.WriteLine(
            $"json parse_giant_ms={parseGiantMs} stringify_giant_ms={stringifyGiantMs} parse_esc_ms={parseEscMs} short_keys_ms={shortKeysMs} checksum={checksum}");
        Console.WriteLine($"elapsed_ms={sw.ElapsedMilliseconds}");
        return giantCount == 10000 && checksum == 1745113832L ? 0 : 1;
    }
}
