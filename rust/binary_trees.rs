use std::time::Instant;

struct Node {
    left: Option<Box<Node>>,
    right: Option<Box<Node>>,
}

fn make_tree(depth: i32) -> Box<Node> {
    if depth <= 0 {
        Box::new(Node { left: None, right: None })
    } else {
        Box::new(Node {
            left: Some(make_tree(depth - 1)),
            right: Some(make_tree(depth - 1)),
        })
    }
}

fn check_tree(n: &Node) -> i64 {
    let l = match &n.left {
        Some(c) => check_tree(c),
        None => 0,
    };
    let r = match &n.right {
        Some(c) => check_tree(c),
        None => 0,
    };
    1 + l + r
}

fn main() {
    let t0 = Instant::now();
    let min_depth = 4;
    let max_depth = 16;
    let stretch_depth = max_depth + 1;
    let stretch_check = check_tree(&make_tree(stretch_depth));
    let long_lived = make_tree(max_depth);
    let mut total_check = 0i64;
    let mut depth = min_depth;
    while depth <= max_depth {
        let iterations = 1 << (max_depth - depth + min_depth);
        let mut check = 0i64;
        for _ in 0..iterations {
            check += check_tree(&make_tree(depth));
        }
        total_check += check;
        depth += 2;
    }
    let long_check = check_tree(&long_lived);
    let elapsed_ms = t0.elapsed().as_millis();
    println!(
        "binary_trees stretch={} long={} total={}\nelapsed_ms={}",
        stretch_check, long_check, total_check, elapsed_ms
    );
    if stretch_check != 262143 || long_check != 131071 {
        std::process::exit(1);
    }
}
