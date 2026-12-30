// F64 Matrix Multiplication Benchmark (256x256, Scalar + Hardware SIMD)
// Exercises F64 arithmetic, nested loop indexing, and Vector256/Vector128 vectorization.
using System.Diagnostics;
using System.Globalization;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Runtime.Intrinsics;
using System.Runtime.Intrinsics.X86;

static class BenchMatMul
{
    static (double[] A, double[] B, double[] CScalar, double[] CSimd) InitMatrices(int n)
    {
        int total = n * n;
        double[] a = new double[total];
        double[] b = new double[total];
        double[] cScalar = new double[total];
        double[] cSimd = new double[total];
        for (int i = 0; i < n; i++)
        {
            int row = i * n;
            for (int j = 0; j < n; j++)
            {
                a[row + j] = ((i * 7 + j * 13) & 255) * 0.01;
                b[row + j] = ((i * 11 + j * 5) & 255) * 0.01;
            }
        }
        return (a, b, cScalar, cSimd);
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    static void MatMulScalar(int n, double[] a, double[] b, double[] c)
    {
        for (int i = 0; i < n; i++)
        {
            int rowOff = i * n;
            for (int k = 0; k < n; k++)
            {
                double aik = a[rowOff + k];
                int bOff = k * n;
                for (int j = 0; j < n; j++)
                {
                    c[rowOff + j] += aik * b[bOff + j];
                }
            }
        }
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    static void MatMulSimd(int n, double[] a, double[] b, double[] c)
    {
        ref double aRef = ref MemoryMarshal.GetArrayDataReference(a);
        ref double bRef = ref MemoryMarshal.GetArrayDataReference(b);
        ref double cRef = ref MemoryMarshal.GetArrayDataReference(c);

        if (Vector256.IsHardwareAccelerated)
        {
            bool useFma = Fma.IsSupported;
            for (int i = 0; i < n; i++)
            {
                int rowOff = i * n;
                ref double cRow = ref Unsafe.Add(ref cRef, rowOff);
                for (int k = 0; k < n; k++)
                {
                    var va = Vector256.Create(Unsafe.Add(ref aRef, rowOff + k));
                    ref double bRow = ref Unsafe.Add(ref bRef, k * n);
                    int j = 0;
                    for (; j + 4 <= n; j += 4)
                    {
                        var vc = Vector256.LoadUnsafe(ref cRow, (nuint)j);
                        var vb = Vector256.LoadUnsafe(ref bRow, (nuint)j);
                        var res = useFma ? Fma.MultiplyAdd(va, vb, vc) : vc + va * vb;
                        res.StoreUnsafe(ref cRow, (nuint)j);
                    }
                    for (; j < n; j++)
                    {
                        Unsafe.Add(ref cRow, j) += Unsafe.Add(ref aRef, rowOff + k) * Unsafe.Add(ref bRow, j);
                    }
                }
            }
        }
        else if (Vector128.IsHardwareAccelerated)
        {
            for (int i = 0; i < n; i++)
            {
                int rowOff = i * n;
                ref double cRow = ref Unsafe.Add(ref cRef, rowOff);
                for (int k = 0; k < n; k++)
                {
                    var va = Vector128.Create(Unsafe.Add(ref aRef, rowOff + k));
                    ref double bRow = ref Unsafe.Add(ref bRef, k * n);
                    int j = 0;
                    for (; j + 2 <= n; j += 2)
                    {
                        var vc = Vector128.LoadUnsafe(ref cRow, (nuint)j);
                        var vb = Vector128.LoadUnsafe(ref bRow, (nuint)j);
                        (vc + va * vb).StoreUnsafe(ref cRow, (nuint)j);
                    }
                    for (; j < n; j++)
                    {
                        Unsafe.Add(ref cRow, j) += Unsafe.Add(ref aRef, rowOff + k) * Unsafe.Add(ref bRow, j);
                    }
                }
            }
        }
        else
        {
            MatMulScalar(n, a, b, c);
        }
    }

    static double ChecksumMatrix(double[] c)
    {
        double sum = 0.0;
        for (int i = 0; i < c.Length; i++)
        {
            sum += c[i] * ((i & 7) + 1);
        }
        return sum;
    }

    static int Main()
    {
        const int n = 256;
        var (a, b, cScalar, cSimd) = InitMatrices(n);

        long tTotal0 = Stopwatch.GetTimestamp();
        long tScalar0 = Stopwatch.GetTimestamp();
        MatMulScalar(n, a, b, cScalar);
        long scalarMs = (long)Stopwatch.GetElapsedTime(tScalar0).TotalMilliseconds;

        long tSimd0 = Stopwatch.GetTimestamp();
        MatMulSimd(n, a, b, cSimd);
        long simdMs = (long)Stopwatch.GetElapsedTime(tSimd0).TotalMilliseconds;
        long elapsedMs = (long)Stopwatch.GetElapsedTime(tTotal0).TotalMilliseconds;

        double sumScalar = ChecksumMatrix(cScalar);
        double sumSimd = ChecksumMatrix(cSimd);
        double diff = Math.Abs(sumScalar - sumSimd);

        Console.WriteLine(string.Create(
            CultureInfo.InvariantCulture,
            $"matmul n=256 scalar_ms={scalarMs} simd_ms={simdMs} sum_scalar={sumScalar:F6} sum_simd={sumSimd:F6}"
        ));
        Console.WriteLine($"elapsed_ms={elapsedMs}");
        return (diff < 0.0001 && sumScalar > 1000000.0) ? 0 : 1;
    }
}
