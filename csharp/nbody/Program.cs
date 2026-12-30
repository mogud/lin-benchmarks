// Benchmarks Game: n-body (5-body solar system, N = 5,000,000 steps)
// Exercises f64 arithmetic, tight loops, and struct/array access.
using System;
using System.Diagnostics;
using System.Globalization;
using System.Runtime.CompilerServices;

internal struct Body
{
    public double X, Y, Z;
    public double Vx, Vy, Vz;
    public double Mass;
}

internal static class Program
{
    private const double Pi = 3.141592653589793;
    private const double SolarMass = 4.0 * Pi * Pi;
    private const double DaysPerYear = 365.24;

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static void Advance(Body[] bodies, double dt)
    {
        int n = bodies.Length;
        for (int i = 0; i < n; i++)
        {
            ref Body bi = ref bodies[i];
            for (int j = i + 1; j < n; j++)
            {
                ref Body bj = ref bodies[j];
                double dx = bi.X - bj.X;
                double dy = bi.Y - bj.Y;
                double dz = bi.Z - bj.Z;
                double d2 = dx * dx + dy * dy + dz * dz;
                double dist = Math.Sqrt(d2);
                double mag = dt / (d2 * dist);

                double mi = bi.Mass * mag;
                double mj = bj.Mass * mag;
                bi.Vx -= dx * mj;
                bi.Vy -= dy * mj;
                bi.Vz -= dz * mj;
                bj.Vx += dx * mi;
                bj.Vy += dy * mi;
                bj.Vz += dz * mi;
            }
        }
        for (int i = 0; i < n; i++)
        {
            ref Body b = ref bodies[i];
            b.X += dt * b.Vx;
            b.Y += dt * b.Vy;
            b.Z += dt * b.Vz;
        }
    }

    private static double Energy(Body[] bodies)
    {
        double e = 0.0;
        int n = bodies.Length;
        for (int i = 0; i < n; i++)
        {
            ref Body bi = ref bodies[i];
            e += 0.5 * bi.Mass * (bi.Vx * bi.Vx + bi.Vy * bi.Vy + bi.Vz * bi.Vz);
            for (int j = i + 1; j < n; j++)
            {
                ref Body bj = ref bodies[j];
                double dx = bi.X - bj.X;
                double dy = bi.Y - bj.Y;
                double dz = bi.Z - bj.Z;
                double dist = Math.Sqrt(dx * dx + dy * dy + dz * dz);
                e -= bi.Mass * bj.Mass / dist;
            }
        }
        return e;
    }

    private static int Main(string[] args)
    {
        int steps = args.Length > 999999 ? 5000001 : 5000000;
        var sw = Stopwatch.StartNew();
        Body[] bodies =
        [
            new Body
            {
                X = 0.0, Y = 0.0, Z = 0.0,
                Vx = 0.0, Vy = 0.0, Vz = 0.0,
                Mass = SolarMass,
            },
            new Body
            {
                X = 4.84143144246472090,
                Y = -1.16032004402742839,
                Z = -0.103622044471123109,
                Vx = 0.00166007664274403694 * DaysPerYear,
                Vy = 0.00769901118419740425 * DaysPerYear,
                Vz = -0.0000690460016972063023 * DaysPerYear,
                Mass = 0.000954791938424326609 * SolarMass,
            },
            new Body
            {
                X = 8.34336671824457987,
                Y = 4.12479856412430479,
                Z = -0.403523417114321381,
                Vx = -0.00276742510726862411 * DaysPerYear,
                Vy = 0.00499852801234917238 * DaysPerYear,
                Vz = 0.0000230417297573763929 * DaysPerYear,
                Mass = 0.000285885980666130812 * SolarMass,
            },
            new Body
            {
                X = 12.8943695621391310,
                Y = -15.1111514016986312,
                Z = -0.223307578892655734,
                Vx = 0.00296460137564761618 * DaysPerYear,
                Vy = 0.00237847173959480950 * DaysPerYear,
                Vz = -0.0000296589568540237556 * DaysPerYear,
                Mass = 0.0000436624404335156298 * SolarMass,
            },
            new Body
            {
                X = 15.3796971148509165,
                Y = -25.9193146099879641,
                Z = 0.179258772950371181,
                Vx = 0.00268067772490389322 * DaysPerYear,
                Vy = 0.00162824170038242295 * DaysPerYear,
                Vz = -0.0000951592254519715870 * DaysPerYear,
                Mass = 0.0000515138902046611451 * SolarMass,
            },
        ];

        double px = 0.0, py = 0.0, pz = 0.0;
        for (int i = 0; i < bodies.Length; i++)
        {
            px += bodies[i].Vx * bodies[i].Mass;
            py += bodies[i].Vy * bodies[i].Mass;
            pz += bodies[i].Vz * bodies[i].Mass;
        }
        bodies[0].Vx = -px / SolarMass;
        bodies[0].Vy = -py / SolarMass;
        bodies[0].Vz = -pz / SolarMass;

        double e0 = Energy(bodies);
        for (int step = 0; step < steps; step++)
        {
            Advance(bodies, 0.01);
        }
        double e1 = Energy(bodies);
        sw.Stop();

        Console.WriteLine(string.Create(CultureInfo.InvariantCulture, $"e0={e0:F15} e1={e1:F15}"));
        Console.WriteLine($"elapsed_ms={sw.ElapsedMilliseconds}");
        return Math.Abs(e0 - (-0.169075163828524)) < 1e-12 &&
               Math.Abs(e1 - (-0.169083133978919)) < 1e-12 ? 0 : 1;
    }
}
