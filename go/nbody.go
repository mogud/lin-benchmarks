// Benchmarks Game: n-body (5-body solar system, N = 5,000,000 steps)
// Exercises F64 arithmetic, tight loops, and struct/array access.
package main

import (
	"fmt"
	"math"
	"os"
	"time"
)

const (
	pi          = 3.141592653589793
	solarMass   = 4.0 * pi * pi
	daysPerYear = 365.24
)

type body struct {
	x, y, z    float64
	vx, vy, vz float64
	mass       float64
}

func advance(bodies []*body, dt float64) {
	n := len(bodies)
	for i := 0; i < n; i++ {
		bi := bodies[i]
		for j := i + 1; j < n; j++ {
			bj := bodies[j]
			dx := bi.x - bj.x
			dy := bi.y - bj.y
			dz := bi.z - bj.z
			d2 := dx*dx + dy*dy + dz*dz
			dist := math.Sqrt(d2)
			mag := dt / (d2 * dist)

			mi := bi.mass * mag
			mj := bj.mass * mag
			bi.vx -= dx * mj
			bi.vy -= dy * mj
			bi.vz -= dz * mj
			bj.vx += dx * mi
			bj.vy += dy * mi
			bj.vz += dz * mi
		}
	}
	for i := 0; i < n; i++ {
		b := bodies[i]
		b.x += dt * b.vx
		b.y += dt * b.vy
		b.z += dt * b.vz
	}
}

func energy(bodies []*body) float64 {
	var e float64
	n := len(bodies)
	for i := 0; i < n; i++ {
		bi := bodies[i]
		e += 0.5 * bi.mass * (bi.vx*bi.vx + bi.vy*bi.vy + bi.vz*bi.vz)
		for j := i + 1; j < n; j++ {
			bj := bodies[j]
			dx := bi.x - bj.x
			dy := bi.y - bj.y
			dz := bi.z - bj.z
			dist := math.Sqrt(dx*dx + dy*dy + dz*dz)
			e -= bi.mass * bj.mass / dist
		}
	}
	return e
}

func main() {
	t0 := time.Now()
	bodies := []*body{
		{
			x: 0.0, y: 0.0, z: 0.0,
			vx: 0.0, vy: 0.0, vz: 0.0,
			mass: solarMass,
		},
		{
			x:    4.84143144246472090,
			y:    -1.16032004402742839,
			z:    -0.103622044471123109,
			vx:   0.00166007664274403694 * daysPerYear,
			vy:   0.00769901118419740425 * daysPerYear,
			vz:   -0.0000690460016972063023 * daysPerYear,
			mass: 0.000954791938424326609 * solarMass,
		},
		{
			x:    8.34336671824457987,
			y:    4.12479856412430479,
			z:    -0.403523417114321381,
			vx:   -0.00276742510726862411 * daysPerYear,
			vy:   0.00499852801234917238 * daysPerYear,
			vz:   0.0000230417297573763929 * daysPerYear,
			mass: 0.000285885980666130812 * solarMass,
		},
		{
			x:    12.8943695621391310,
			y:    -15.1111514016986312,
			z:    -0.223307578892655734,
			vx:   0.00296460137564761618 * daysPerYear,
			vy:   0.00237847173959480950 * daysPerYear,
			vz:   -0.0000296589568540237556 * daysPerYear,
			mass: 0.0000436624404335156298 * solarMass,
		},
		{
			x:    15.3796971148509165,
			y:    -25.9193146099879641,
			z:    0.179258772950371181,
			vx:   0.00268067772490389322 * daysPerYear,
			vy:   0.00162824170038242295 * daysPerYear,
			vz:   -0.0000951592254519715870 * daysPerYear,
			mass: 0.0000515138902046611451 * solarMass,
		},
	}

	var px, py, pz float64
	for _, b := range bodies {
		px += b.vx * b.mass
		py += b.vy * b.mass
		pz += b.vz * b.mass
	}
	bodies[0].vx = -px / solarMass
	bodies[0].vy = -py / solarMass
	bodies[0].vz = -pz / solarMass

	e0 := energy(bodies)
	for step := 0; step < 5000000; step++ {
		advance(bodies, 0.01)
	}
	e1 := energy(bodies)
	ms := time.Since(t0).Milliseconds()
	fmt.Printf("e0=%.15f e1=%.15f\nelapsed_ms=%d\n", e0, e1, ms)
	if math.Abs(e0-(-0.169075163828524)) > 1e-12 || math.Abs(e1-(-0.169083133978919)) > 1e-12 {
		os.Exit(1)
	}
}
