// M:N Goroutine + Channel Token Ring Benchmark
// 100 goroutines in a ring passing a token 100,000 hops (1,000 full laps).
package main

import (
	"fmt"
	"os"
	"time"
)

func main() {
	t0 := time.Now()
	const nNodes = 100
	const hops int64 = 100000

	chs := make([]chan int64, nNodes)
	for i := 0; i < nNodes; i++ {
		chs[i] = make(chan int64, 1)
	}

	done := make(chan int64, 1)
	for i := 0; i < nNodes; i++ {
		cur := chs[i]
		next := chs[(i+1)%nNodes]
		go func() {
			for v := range cur {
				if v <= 0 {
					done <- 0
					return
				}
				next <- v - 1
			}
		}()
	}

	chs[0] <- hops
	fin := <-done
	for i := 0; i < nNodes; i++ {
		close(chs[i])
	}
	dur := time.Since(t0)
	ms := dur.Milliseconds()
	us := dur.Microseconds()
	fmt.Printf("ring nodes=%d hops=%d final=%d\nelapsed_ms=%d\nelapsed_us=%d\n", nNodes, hops, fin, ms, us)
	if fin != 0 {
		os.Exit(1)
	}
}
