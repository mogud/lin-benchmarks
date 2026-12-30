// Benchmarks Game: fannkuch-redux (N = 10)
// Exercises tight integer loops, array indexing, and branch codegen.
package main

import (
	"fmt"
	"os"
	"time"
)

func fannkuch(n int) (int64, int64) {
	var perm [16]int
	var perm1 [16]int
	var count [16]int
	for i := 0; i < n; i++ {
		perm1[i] = i
	}
	var maxFlips int64
	var checksum int64
	var permCount int64
	r := n

	for {
		for r != 1 {
			count[r-1] = r
			r--
		}
		for i := 0; i < n; i++ {
			perm[i] = perm1[i]
		}
		var flips int64
		k := perm[0]
		for k != 0 {
			k2 := (k + 1) >> 1
			for i := 0; i < k2; i++ {
				perm[i], perm[k-i] = perm[k-i], perm[i]
			}
			flips++
			k = perm[0]
		}
		if flips > maxFlips {
			maxFlips = flips
		}
		if (permCount & 1) == 0 {
			checksum += flips
		} else {
			checksum -= flips
		}

		for {
			if r == n {
				return checksum, maxFlips
			}
			perm0 := perm1[0]
			for i := 0; i < r; i++ {
				perm1[i] = perm1[i+1]
			}
			perm1[r] = perm0
			count[r]--
			if count[r] > 0 {
				break
			}
			r++
		}
		permCount++
	}
}

func main() {
	t0 := time.Now()
	checksum, maxFlips := fannkuch(10)
	ms := time.Since(t0).Milliseconds()
	fmt.Printf("checksum=%d max_flips=%d\nelapsed_ms=%d\n", checksum, maxFlips, ms)
	if checksum != 73196 || maxFlips != 38 {
		os.Exit(1)
	}
}
