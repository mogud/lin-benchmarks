use std::cell::Cell;
use std::hint::black_box;
use std::time::Instant;

struct GraphNode {
    id: i64,
    weight: i64,
    next: Cell<*const GraphNode>,
    cross: Cell<*const GraphNode>,
}

struct TempObj {
    a: i64,
    b: i64,
    c: i64,
    d: i64,
}

fn main() {
    let live_nodes = 200_000usize;
    let temp_count = 500_000i64;
    let t0 = Instant::now();

    let mut nodes: Vec<Box<GraphNode>> = Vec::with_capacity(live_nodes);
    for i in 0..live_nodes {
        nodes.push(Box::new(GraphNode {
            id: i as i64,
            weight: ((i as i64) & 1023) + 1,
            next: Cell::new(std::ptr::null()),
            cross: Cell::new(std::ptr::null()),
        }));
    }
    for i in 0..live_nodes {
        let next_ptr: *const GraphNode = &*nodes[(i + 1) % live_nodes];
        let cross_ptr: *const GraphNode = &*nodes[(i * 131 + 17) % live_nodes];
        nodes[i].next.set(next_ptr);
        nodes[i].cross.set(cross_ptr);
    }

    let mut ring: Vec<Option<Box<TempObj>>> = (0..64).map(|_| None).collect();
    let mut temp_checksum = 0i64;
    for i in 0..temp_count {
        let live_w = nodes[(i as usize) % live_nodes].weight;
        let tmp = black_box(Box::new(TempObj {
            a: i,
            b: live_w,
            c: (i & 255) + 1,
            d: (i * 5 + 3) & 511,
        }));
        let slot = (i & 63) as usize;
        if let Some(prev) = ring[slot].as_ref() {
            temp_checksum += prev.a + prev.b + prev.c + prev.d;
        }
        ring[slot] = Some(tmp);
    }
    for rem in ring.iter().flatten() {
        temp_checksum += rem.a + rem.b + rem.c + rem.d;
    }

    let mut graph_checksum = 0i64;
    let mut errors = 0i64;
    for i in 0..live_nodes {
        let cur = &nodes[i];
        if cur.id != i as i64 {
            errors += 1;
        }
        let exp_next = ((i + 1) % live_nodes) as i64;
        let exp_cross = ((i * 131 + 17) % live_nodes) as i64;
        let nw = unsafe {
            let p = cur.next.get();
            if p.is_null() || (*p).id != exp_next {
                errors += 1;
                0
            } else {
                (*p).weight
            }
        };
        let cw = unsafe {
            let p = cur.cross.get();
            if p.is_null() || (*p).id != exp_cross {
                errors += 1;
                0
            } else {
                (*p).weight
            }
        };
        graph_checksum += cur.weight + nw + cw;
    }
    let elapsed_ms = t0.elapsed().as_millis();
    println!(
        "gc_graph graph_checksum={} temp_checksum={} errors={}\nelapsed_ms={}",
        graph_checksum, temp_checksum, errors, elapsed_ms
    );
    if graph_checksum != 307162080 || temp_checksum != 125447649056 || errors != 0 {
        std::process::exit(1);
    }
}
