// Multi-core M:N Scheduler Contention Benchmark
// Exercises per-P work-stealing deque, per-worker park/unpark state,
// and contended global scheduler operations across all available OS worker threads
// without user-level shared mutable state.
package main

import (
	"fmt"
	"runtime"
	"sync"
	"time"
)

func benchWorkStealFanOut(nProcs, waves, batchPerProc int64) int64 {
	var total int64
	for w := int64(0); w < waves; w++ {
		prodSums := make([]int64, nProcs)
		var wgProd sync.WaitGroup
		wgProd.Add(int(nProcs))
		for p := int64(0); p < nProcs; p++ {
			pIdx := p
			base := w*10000 + p*batchPerProc
			go func() {
				defer wgProd.Done()
				leafSums := make([]int64, batchPerProc)
				var wgLeaf sync.WaitGroup
				wgLeaf.Add(int(batchPerProc))
				for j := int64(0); j < batchPerProc; j++ {
					jIdx := j
					seed := base + j
					go func() {
						defer wgLeaf.Done()
						x := seed*6364136223846793005 + 1442695040888963407
						x = x ^ (x >> 17)
						leafSums[jIdx] = (x & 0xFFFF) + 1
					}()
				}
				wgLeaf.Wait()
				var sum int64
				for _, v := range leafSums {
					sum += v
				}
				prodSums[pIdx] = sum
			}()
		}
		wgProd.Wait()
		for _, v := range prodSums {
			total += v
		}
	}
	return total
}

func benchIndependentChanPingPong(nPairs, rounds int64) int64 {
	pairSums := make([]int64, nPairs)
	var wg sync.WaitGroup
	wg.Add(int(nPairs))
	for i := int64(0); i < nPairs; i++ {
		pairID := i
		req := make(chan int64, 1)
		resp := make(chan int64, 1)
		respDone := make(chan int64, 1)
		go func() {
			var acc int64
			for r := int64(0); r < rounds; r++ {
				v, ok := <-req
				if !ok {
					break
				}
				acc += v
				resp <- v + 1
			}
			respDone <- acc
		}()
		go func() {
			defer wg.Done()
			var sum int64
			for r := int64(0); r < rounds; r++ {
				req <- pairID + r
				v, ok := <-resp
				if !ok {
					break
				}
				sum += v
			}
			rSum := <-respDone
			close(req)
			close(resp)
			pairSums[pairID] = sum + rSum
		}()
	}
	wg.Wait()
	var total int64
	for _, v := range pairSums {
		total += v
	}
	return total
}

func benchYieldSpawnStorm(nWorkers, yieldsPerCoro int64) int64 {
	workerSums := make([]int64, nWorkers)
	var wg sync.WaitGroup
	wg.Add(int(nWorkers))
	for i := int64(0); i < nWorkers; i++ {
		id := i
		go func() {
			defer wg.Done()
			var acc int64
			for k := int64(0); k < yieldsPerCoro; k++ {
				runtime.Gosched()
				acc += (id + k) & 7
			}
			workerSums[id] = acc
		}()
	}
	wg.Wait()
	var total int64
	for _, v := range workerSums {
		total += v
	}
	return total
}

func main() {
	nProcs := int64(runtime.GOMAXPROCS(0))
	tAll := time.Now()

	t0 := time.Now()
	fanSum := benchWorkStealFanOut(nProcs, 128, 48)
	fanMs := time.Since(t0).Milliseconds()

	t1 := time.Now()
	ppSum := benchIndependentChanPingPong(nProcs, 24000)
	ppMs := time.Since(t1).Milliseconds()

	t2 := time.Now()
	yldSum := benchYieldSpawnStorm(nProcs*4, 25000)
	yldMs := time.Since(t2).Milliseconds()

	elapsedMs := time.Since(tAll).Milliseconds()
	fmt.Printf("procs=%d worksteal_ms=%d sum=%d\n", nProcs, fanMs, fanSum)
	fmt.Printf("procs=%d chan_pingpong_ms=%d sum=%d\n", nProcs, ppMs, ppSum)
	fmt.Printf("procs=%d yield_storm_ms=%d sum=%d\n", nProcs, yldMs, yldSum)
	fmt.Printf("elapsed_ms=%d\n", elapsedMs)
}
