package main

import (
	"fmt"
	"math"
	"os"
	"time"
)

func initMatrices(n int) ([]float64, []float64, []float64, []float64) {
	total := n * n
	a := make([]float64, total)
	b := make([]float64, total)
	c1 := make([]float64, total)
	c2 := make([]float64, total)
	for i := 0; i < n; i++ {
		for j := 0; j < n; j++ {
			a[i*n+j] = float64((i*7+j*13)&255) * 0.01
			b[i*n+j] = float64((i*11+j*5)&255) * 0.01
		}
	}
	return a, b, c1, c2
}

func matmulScalar(n int, a, b, c []float64) {
	for i := 0; i < n; i++ {
		rowOff := i * n
		for k := 0; k < n; k++ {
			aik := a[rowOff+k]
			bOff := k * n
			for j := 0; j < n; j++ {
				c[rowOff+j] += aik * b[bOff+j]
			}
		}
	}
}

func matmulUnrolled2(n int, a, b, c []float64) {
	for i := 0; i < n; i++ {
		rowOff := i * n
		for k := 0; k < n; k++ {
			aik := a[rowOff+k]
			bOff := k * n
			for j := 0; j+2 <= n; j += 2 {
				c[rowOff+j] += aik * b[bOff+j]
				c[rowOff+j+1] += aik * b[bOff+j+1]
			}
		}
	}
}

func checksum(c []float64) float64 {
	sum := 0.0
	for i, v := range c {
		sum += v * float64((i&7)+1)
	}
	return sum
}

func main() {
	n := 256
	a, b, c1, c2 := initMatrices(n)
	tTotal := time.Now()
	t1 := time.Now()
	matmulScalar(n, a, b, c1)
	scalarMs := time.Since(t1).Milliseconds()
	t2 := time.Now()
	matmulUnrolled2(n, a, b, c2)
	simdMs := time.Since(t2).Milliseconds()
	elapsedMs := time.Since(tTotal).Milliseconds()
	s1 := checksum(c1)
	s2 := checksum(c2)
	fmt.Printf("matmul n=256 scalar_ms=%d simd_ms=%d sum_scalar=%.4f sum_simd=%.4f\nelapsed_ms=%d\n", scalarMs, simdMs, s1, s2, elapsedMs)
	if math.Abs(s1-s2) >= 0.0001 || s1 <= 1e6 {
		os.Exit(1)
	}
}
