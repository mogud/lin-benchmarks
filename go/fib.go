package main

import (
	"fmt"
	"os"
	"time"
)

var sink int64

func fib(n int64) int64 {
	if n < 2 {
		return n
	}
	return fib(n-1) + fib(n-2)
}

func main() {
	var n int64 = 40
	sink = n
	n = sink
	t0 := time.Now()
	ans := fib(n)
	sink = ans
	elapsedMs := time.Since(t0).Milliseconds()
	fmt.Printf("fib n=%d result=%d\nelapsed_ms=%d\n", n, ans, elapsedMs)
	if ans != 102334155 {
		os.Exit(1)
	}
}
