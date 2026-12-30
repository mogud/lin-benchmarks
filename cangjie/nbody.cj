// Benchmarks Game: n-body (5-body solar system, N = 5,000,000 steps)
// 1:1 equivalent to lin/nbody.lin.
import std.convert.*
import std.math.*
import std.time.*

const PI: Float64 = 3.141592653589793
const SOLAR_MASS: Float64 = 4.0 * PI * PI
const DAYS_PER_YEAR: Float64 = 365.24

class Body {
    var x: Float64
    var y: Float64
    var z: Float64
    var vx: Float64
    var vy: Float64
    var vz: Float64
    let mass: Float64

    init(x: Float64, y: Float64, z: Float64, vx: Float64, vy: Float64, vz: Float64, mass: Float64) {
        this.x = x
        this.y = y
        this.z = z
        this.vx = vx
        this.vy = vy
        this.vz = vz
        this.mass = mass
    }
}

func advance(bodies: Array<Body>, dt: Float64): Unit {
    let n = bodies.size
    var i: Int64 = 0
    while (i < n) {
        let bi = bodies[i]
        var j: Int64 = i + 1
        while (j < n) {
            let bj = bodies[j]
            let dx = bi.x - bj.x
            let dy = bi.y - bj.y
            let dz = bi.z - bj.z
            let d2 = dx * dx + dy * dy + dz * dz
            let dist = sqrt(d2)
            let mag = dt / (d2 * dist)

            let mi = bi.mass * mag
            let mj = bj.mass * mag
            bi.vx -= dx * mj
            bi.vy -= dy * mj
            bi.vz -= dz * mj
            bj.vx += dx * mi
            bj.vy += dy * mi
            bj.vz += dz * mi
            j += 1
        }
        i += 1
    }
    i = 0
    while (i < n) {
        let b = bodies[i]
        b.x += dt * b.vx
        b.y += dt * b.vy
        b.z += dt * b.vz
        i += 1
    }
}

func energy(bodies: Array<Body>): Float64 {
    var e: Float64 = 0.0
    let n = bodies.size
    var i: Int64 = 0
    while (i < n) {
        let bi = bodies[i]
        e += 0.5 * bi.mass * (bi.vx * bi.vx + bi.vy * bi.vy + bi.vz * bi.vz)
        var j: Int64 = i + 1
        while (j < n) {
            let bj = bodies[j]
            let dx = bi.x - bj.x
            let dy = bi.y - bj.y
            let dz = bi.z - bj.z
            let dist = sqrt(dx * dx + dy * dy + dz * dz)
            e -= bi.mass * bj.mass / dist
            j += 1
        }
        i += 1
    }
    return e
}

main(): Int64 {
    let t0 = MonoTime.now()
    let bodies: Array<Body> = [
        Body(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, SOLAR_MASS),
        Body(
            4.84143144246472090,
            -1.16032004402742839,
            -0.103622044471123109,
            0.00166007664274403694 * DAYS_PER_YEAR,
            0.00769901118419740425 * DAYS_PER_YEAR,
            -0.0000690460016972063023 * DAYS_PER_YEAR,
            0.000954791938424326609 * SOLAR_MASS
        ),
        Body(
            8.34336671824457987,
            4.12479856412430479,
            -0.403523417114321381,
            -0.00276742510726862411 * DAYS_PER_YEAR,
            0.00499852801234917238 * DAYS_PER_YEAR,
            0.0000230417297573763929 * DAYS_PER_YEAR,
            0.000285885980666130812 * SOLAR_MASS
        ),
        Body(
            12.8943695621391310,
            -15.1111514016986312,
            -0.223307578892655734,
            0.00296460137564761618 * DAYS_PER_YEAR,
            0.00237847173959480950 * DAYS_PER_YEAR,
            -0.0000296589568540237556 * DAYS_PER_YEAR,
            0.0000436624404335156298 * SOLAR_MASS
        ),
        Body(
            15.3796971148509165,
            -25.9193146099879641,
            0.179258772950371181,
            0.00268067772490389322 * DAYS_PER_YEAR,
            0.00162824170038242295 * DAYS_PER_YEAR,
            -0.0000951592254519715870 * DAYS_PER_YEAR,
            0.0000515138902046611451 * SOLAR_MASS
        )
    ]

    var px: Float64 = 0.0
    var py: Float64 = 0.0
    var pz: Float64 = 0.0
    for (b in bodies) {
        px += b.vx * b.mass
        py += b.vy * b.mass
        pz += b.vz * b.mass
    }
    let sun = bodies[0]
    sun.vx = -px / SOLAR_MASS
    sun.vy = -py / SOLAR_MASS
    sun.vz = -pz / SOLAR_MASS

    let e0 = energy(bodies)
    var step: Int64 = 0
    while (step < 5000000) {
        advance(bodies, 0.01)
        step += 1
    }
    let e1 = energy(bodies)
    let elapsedMs = (MonoTime.now() - t0).toMilliseconds()
    println("e0=${e0.format(".15")} e1=${e1.format(".15")}")
    println("elapsed_ms=${elapsedMs}")
    return 0
}
