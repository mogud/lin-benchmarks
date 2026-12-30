package main

import (
	"fmt"
	"os"
	"time"
)

func runSieve(n int) (int64, int64) {
	isComp := make([]byte, n+1)
	for p := 2; p*p <= n; p++ {
		if isComp[p] == 0 {
			for j := p * p; j <= n; j += p {
				isComp[j] = 1
			}
		}
	}
	var count, sum int64
	for i := 2; i <= n; i++ {
		if isComp[i] == 0 {
			count++
			sum += int64(i)
		}
	}
	return count, sum
}

func main() {
	t0 := time.Now()
	count, sum := runSieve(2000000)
	elapsedMs := time.Since(t0).Milliseconds()
	fmt.Printf("sieve n=2000000 primes=%d sum=%d\nelapsed_ms=%d\n", count, sum, elapsedMs)
	if count != 148933 || sum != 142913828922 {
		os.Exit(1)
	}
}
