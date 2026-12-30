import std.time.*

class Node {
    let left: ?Node
    let right: ?Node

    init(left: ?Node, right: ?Node) {
        this.left = left
        this.right = right
    }
}

func makeTree(depth: Int64): Node {
    if (depth <= 0) {
        return Node(None, None)
    }
    return Node(Some(makeTree(depth - 1)), Some(makeTree(depth - 1)))
}

func checkTree(n: Node): Int64 {
    let l: Int64 = match (n.left) {
        case Some(c) => checkTree(c)
        case None => 0
    }
    let r: Int64 = match (n.right) {
        case Some(c) => checkTree(c)
        case None => 0
    }
    return 1 + l + r
}

main(): Int64 {
    let t0 = MonoTime.now()
    let minDepth: Int64 = 4
    let maxDepth: Int64 = 16
    let stretchDepth = maxDepth + 1

    let stretchCheck = checkTree(makeTree(stretchDepth))
    println("stretch tree of depth ${stretchDepth}\t check: ${stretchCheck}")

    let longLived = makeTree(maxDepth)

    var depth = minDepth
    while (depth <= maxDepth) {
        let iterations: Int64 = 1 << (maxDepth - depth + minDepth)
        var check: Int64 = 0
        var i: Int64 = 0
        while (i < iterations) {
            check += checkTree(makeTree(depth))
            i += 1
        }
        println("${iterations}\t trees of depth ${depth}\t check: ${check}")
        depth += 2
    }

    let longCheck = checkTree(longLived)
    let ms = (MonoTime.now() - t0).toMilliseconds()
    println("long lived tree of depth ${maxDepth}\t check: ${longCheck}")
    println("elapsed_ms=${ms}")
    if (stretchCheck == 262143 && longCheck == 131071) {
        return 0
    }
    return 1
}
