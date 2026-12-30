package main

import (
	"fmt"
	"os"
	"time"
)

type Node struct {
	left  *Node
	right *Node
}

func makeTree(depth int) *Node {
	if depth <= 0 {
		return &Node{}
	}
	return &Node{left: makeTree(depth - 1), right: makeTree(depth - 1)}
}

func checkTree(n *Node) int {
	if n.left == nil {
		return 1
	}
	return 1 + checkTree(n.left) + checkTree(n.right)
}

func main() {
	t0 := time.Now()
	minDepth := 4
	maxDepth := 16
	stretchDepth := maxDepth + 1
	stretchCheck := checkTree(makeTree(stretchDepth))
	longLived := makeTree(maxDepth)
	var totalCheck int
	for depth := minDepth; depth <= maxDepth; depth += 2 {
		iterations := 1 << (maxDepth - depth + minDepth)
		check := 0
		for i := 0; i < iterations; i++ {
			check += checkTree(makeTree(depth))
		}
		totalCheck += check
	}
	longCheck := checkTree(longLived)
	elapsedMs := time.Since(t0).Milliseconds()
	fmt.Printf("binary_trees stretch=%d long=%d total=%d\nelapsed_ms=%d\n", stretchCheck, longCheck, totalCheck, elapsedMs)
	if stretchCheck != 262143 || longCheck != 131071 {
		os.Exit(1)
	}
}
