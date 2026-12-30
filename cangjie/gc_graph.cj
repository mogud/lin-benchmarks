import std.time.*

const LIVE_NODES: Int64 = 200000
const TEMP_COUNT: Int64 = 500000
const RING_SIZE: Int64 = 64
const EXPECTED_GRAPH_CHECKSUM: Int64 = 307162080
const EXPECTED_TEMP_CHECKSUM: Int64 = 125447649056

class GraphNode {
    let id: Int64
    let weight: Int64
    var next: ?GraphNode = None
    var cross: ?GraphNode = None

    init(id: Int64, weight: Int64) {
        this.id = id
        this.weight = weight
    }
}

class TempObj {
    let a: Int64
    let b: Int64
    let c: Int64
    let d: Int64

    init(a: Int64, b: Int64, c: Int64, d: Int64) {
        this.a = a
        this.b = b
        this.c = c
        this.d = d
    }
}

func buildLiveGraph(n: Int64): Array<GraphNode> {
    let nodes = Array<GraphNode>(n) { i =>
        GraphNode(i, (i & 1023) + 1)
    }
    var i: Int64 = 0
    while (i < n) {
        let nextIdx = (i + 1) % n
        let crossIdx = (i * 131 + 17) % n
        nodes[i].next = Some(nodes[nextIdx])
        nodes[i].cross = Some(nodes[crossIdx])
        i += 1
    }
    return nodes
}

func runTempChurn(nodes: Array<GraphNode>, tempCount: Int64): Int64 {
    let n = nodes.size
    let ring = Array<?TempObj>(RING_SIZE, repeat: None)
    var checksum: Int64 = 0
    var i: Int64 = 0
    while (i < tempCount) {
        let liveNode = nodes[i % n]
        let tmp = TempObj(
            i,
            liveNode.weight,
            (i & 255) + 1,
            (i * 5 + 3) & 511
        )
        let slot = i & 63
        if (let Some(prev) <- ring[slot]) {
            checksum += prev.a + prev.b + prev.c + prev.d
        }
        ring[slot] = Some(tmp)
        i += 1
    }
    var s: Int64 = 0
    while (s < RING_SIZE) {
        if (let Some(rem) <- ring[s]) {
            checksum += rem.a + rem.b + rem.c + rem.d
        }
        s += 1
    }
    return checksum
}

func verifyGraph(nodes: Array<GraphNode>): (Int64, Int64) {
    let n = nodes.size
    var checksum: Int64 = 0
    var errors: Int64 = 0
    var i: Int64 = 0
    while (i < n) {
        let cur = nodes[i]
        if (cur.id != i) {
            errors += 1
        }
        let expectedNext = (i + 1) % n
        let expectedCross = (i * 131 + 17) % n
        let nextWeight: Int64 = match (cur.next) {
            case Some(nx) =>
                if (nx.id != expectedNext) {
                    errors += 1
                }
                nx.weight
            case None =>
                errors += 1
                0
        }
        let crossWeight: Int64 = match (cur.cross) {
            case Some(cx) =>
                if (cx.id != expectedCross) {
                    errors += 1
                }
                cx.weight
            case None =>
                errors += 1
                0
        }
        checksum += cur.weight + nextWeight + crossWeight
        i += 1
    }
    return (checksum, errors)
}

main(): Int64 {
    let t0 = MonoTime.now()
    let nodes = buildLiveGraph(LIVE_NODES)
    let tempChecksum = runTempChurn(nodes, TEMP_COUNT)
    let (graphChecksum, edgeErrors) = verifyGraph(nodes)
    let elapsedMs = (MonoTime.now() - t0).toMilliseconds()
    println("gc_graph live=${LIVE_NODES} temp=${TEMP_COUNT} graph_checksum=${graphChecksum} temp_checksum=${tempChecksum} errors=${edgeErrors}")
    println("elapsed_ms=${elapsedMs}")
    if (graphChecksum == EXPECTED_GRAPH_CHECKSUM && tempChecksum == EXPECTED_TEMP_CHECKSUM && edgeErrors == 0) {
        return 0
    }
    return 1
}
