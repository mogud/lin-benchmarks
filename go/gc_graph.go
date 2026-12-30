package main

import (
	"fmt"
	"os"
	"time"
)

type GraphNode struct {
	id     int64
	weight int64
	next   *GraphNode
	cross  *GraphNode
}

type TempObj struct {
	a, b, c, d int64
}

var globalTempRing []*TempObj

func buildLiveGraph(n int64) []*GraphNode {
	nodes := make([]*GraphNode, n)
	for i := int64(0); i < n; i++ {
		nodes[i] = &GraphNode{id: i, weight: (i & 1023) + 1}
	}
	for i := int64(0); i < n; i++ {
		nodes[i].next = nodes[(i+1)%n]
		nodes[i].cross = nodes[(i*131+17)%n]
	}
	return nodes
}

func runTempChurn(nodes []*GraphNode, tempCount int64) int64 {
	n := int64(len(nodes))
	ring := make([]*TempObj, 64)
	globalTempRing = ring
	var checksum int64
	for i := int64(0); i < tempCount; i++ {
		liveNode := nodes[i%n]
		tmp := &TempObj{
			a: i,
			b: liveNode.weight,
			c: (i & 255) + 1,
			d: (i*5 + 3) & 511,
		}
		slot := i & 63
		if prev := ring[slot]; prev != nil {
			checksum += prev.a + prev.b + prev.c + prev.d
		}
		ring[slot] = tmp
	}
	for _, rem := range ring {
		if rem != nil {
			checksum += rem.a + rem.b + rem.c + rem.d
		}
	}
	return checksum
}

func verifyGraph(nodes []*GraphNode) (int64, int64) {
	n := int64(len(nodes))
	var checksum, errors int64
	for i := int64(0); i < n; i++ {
		cur := nodes[i]
		if cur.id != i {
			errors++
		}
		if cur.next == nil || cur.next.id != (i+1)%n {
			errors++
		}
		if cur.cross == nil || cur.cross.id != (i*131+17)%n {
			errors++
		}
		checksum += cur.weight + cur.next.weight + cur.cross.weight
	}
	return checksum, errors
}

func main() {
	t0 := time.Now()
	nodes := buildLiveGraph(200000)
	tempSum := runTempChurn(nodes, 500000)
	graphSum, errs := verifyGraph(nodes)
	elapsedMs := time.Since(t0).Milliseconds()
	fmt.Printf("gc_graph graph_checksum=%d temp_checksum=%d errors=%d\nelapsed_ms=%d\n", graphSum, tempSum, errs, elapsedMs)
	if graphSum != 307162080 || tempSum != 125447649056 || errs != 0 {
		os.Exit(1)
	}
}
