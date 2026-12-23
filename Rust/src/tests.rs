// SPDX-License-Identifier: Apache-2.0
use crate::render::{Options, Status, check_output, render};
use crate::validate::{Limits, is_safe_font_name, locate};

fn options(engine: u32) -> Options {
    Options {
        engine,
        maximum_length: 1_000_000,
        limits: Limits { maximum_nodes: 10_000, maximum_edges: 20_000 },
        maximum_dimension: 16_384.0,
    }
}

fn svg(source: &str) -> String {
    render(source, &options(0)).unwrap_or_else(|failure| panic!("{failure:?}")).svg
}

fn rejected(source: &str) -> crate::render::Failure {
    render(source, &options(0)).expect_err(source)
}

const FLOW: &str = "digraph G { rankdir=LR; node [shape=box, style=\"rounded,filled\", fillcolor=\"#e8f0fe\"];\n start -> parse -> render -> done; parse -> error [label=\"invalid\", color=red];\n subgraph cluster_core { label=\"Core\"; parse; render; } }";

#[test]
fn renders_a_standalone_svg_with_its_size() {
    let output = render(FLOW, &options(0)).unwrap();
    assert!(output.svg.starts_with("<svg width=\""), "no XML declaration, doctype or comments before the root");
    assert!(output.svg.contains("xmlns=\"http://www.w3.org/2000/svg\""));
    assert!(output.width > 100.0 && output.height > 30.0);
    assert!(output.svg.contains(">Core</text>"));
    assert!(!output.svg.contains("fill=\"white\""), "the background is transparent: {}", &output.svg[..400]);
}

#[test]
fn every_engine_renders_deterministically() {
    let graph = "graph G { a -- b -- c -- d -- a; a -- c; b -- e -- f -- b; subgraph cluster_x { g; h } g -- a; }";
    let mut outputs = Vec::new();
    for engine in 1..=8 {
        let first = render(graph, &options(engine)).unwrap_or_else(|f| panic!("engine {engine}: {f:?}")).svg;
        let again = render(graph, &options(engine)).unwrap().svg;
        assert_eq!(first, again, "engine {engine}");
        outputs.push(first);
    }
    outputs.dedup();
    assert!(outputs.len() >= 6, "engines lay out differently");
}

#[test]
fn layout_attribute_takes_precedence() {
    let with_attribute = svg("graph { layout=circo; a -- b -- c -- d -- a }");
    let with_option = render("graph { a -- b -- c -- d -- a }", &options(6)).unwrap().svg;
    assert_eq!(with_attribute.matches("<ellipse").count(), 4);
    assert_eq!(with_attribute.split("<g id=\"node1\"").nth(1).map(|s| &s[..200]), with_option.split("<g id=\"node1\"").nth(1).map(|s| &s[..200]));
}

#[test]
fn syntax_errors_have_positions() {
    let failure = rejected("digraph {\n  a -> ;\n}");
    assert_eq!(failure.status, Status::InvalidInput);
    assert_eq!(failure.line, 2);
    assert!(failure.message.contains("syntax error"), "{}", failure.message);
    assert_eq!(rejected("").status, Status::InvalidInput);
    assert_eq!(rejected("digraph a { x }\ndigraph b { y }").message, "The source contains more than one graph");
    // As in Graphviz, text after a graph's closing brace on the same line is never read.
    assert!(svg("digraph a { x } digraph b { y [URL=\"z\"] }").contains("<title>x</title>"));
}

#[test]
fn links_images_and_files_are_rejected() {
    let cases = [
        ("digraph { a [URL=\"https://example.com\"] }", "URL"),
        ("digraph { a [href=\"javascript:alert(1)\"] }", "href"),
        ("digraph { a -> b [edgeURL=\"x\"] }", "edgeURL"),
        ("digraph { node [target=\"_blank\"]; a }", "target"),
        ("digraph { a [image=\"/etc/hosts\"] }", "image"),
        ("digraph { imagepath=\"/etc\"; a }", "imagepath"),
        ("digraph { a [shape=custom, shapefile=\"/etc/hosts\"] }", "shapefile"),
        ("digraph { stylesheet=\"https://example.com/x.css\"; a }", "stylesheet"),
        ("digraph { subgraph cluster_a { URL=\"x\"; a } }", "URL"),
        ("digraph { a [label=<<TABLE><TR><TD><IMG SRC=\"/etc/hosts\"/></TD></TR></TABLE>>] }", "IMG"),
        ("digraph { a [label=<<TABLE HREF=\"https://x\"><TR><TD>a</TD></TR></TABLE>>] }", "HREF"),
        ("digraph { a [label=<<TABLE><TR><TD TARGET=\"x\">a</TD></TR></TABLE>>] }", "TARGET"),
    ];
    for (source, key) in cases {
        let failure = rejected(source);
        assert_eq!(failure.status, Status::InvalidInput, "{source}");
        assert!(failure.message.contains(key), "{source}: {}", failure.message);
        assert!(failure.line == 1 && failure.column > 1, "{source}: located at {}:{}", failure.line, failure.column);
    }
    let located = rejected("digraph {\n  a;\n  b [label=\"x\", URL=\"y\"];\n}");
    assert_eq!((located.line, located.column), (3, 17));
}

#[test]
fn font_names_cant_add_attributes() {
    let failure = rejected("digraph { a [fontname=\"x\\\" onload=\\\"y\"] }");
    assert_eq!(failure.status, Status::InvalidInput);
    assert!(failure.message.contains("font name"));
    let html = rejected("digraph { a [label=<<FONT FACE=\"x&quot; onload=&quot;y\">a</FONT>>] }");
    assert!(html.message.contains("font name"), "{}", html.message);
    assert!(is_safe_font_name("Helvetica Neue, Arial") && !is_safe_font_name("a\"b") && !is_safe_font_name(""));
    let output = svg("digraph { a [fontname=\"Helvetica Neue\", label=<<FONT FACE=\"Courier\">a</FONT>>] }");
    assert!(output.contains("Courier"));
}

#[test]
fn strings_are_escaped() {
    let output = svg("digraph { a [label=\"x\\\" onload=\\\"y <script>\", id=\"i\\\" onmouseover=\\\"w\", class=\"c\\\"><script>\", tooltip=\"t\\\" x=\\\"\"]; a -> b [label=\"&\"]; c [comment=\"--><script>alert(1)</script><!--\"] }");
    check_output(&output).expect("the output passes the check");
    assert!(!output.contains("<script"));
    assert!(output.contains("<a xlink:title=\"t&quot; x=&quot;\">"), "a tooltip is an <a> without a link");
}

#[test]
fn work_is_bounded() {
    let mut tight = options(0);
    tight.limits = Limits { maximum_nodes: 3, maximum_edges: 2 };
    let nodes = render("digraph { a; b; c; d }", &tight).expect_err("nodes");
    assert_eq!(nodes.status, Status::LimitExceeded);
    let edges = render("digraph { {a b} -> {c} }", &tight).unwrap();
    assert!(edges.svg.contains("<svg"));
    assert_eq!(render("digraph { {a b c} -> {a b c} }", &tight).expect_err("edges").status, Status::LimitExceeded);
    assert_eq!(rejected("graph { layout=neato; maxiter=\"1e12\"; a -- b }").status, Status::InvalidInput);
    assert_eq!(rejected("digraph { nslimit=\"1e9\"; a }").status, Status::InvalidInput);
    assert_eq!(rejected("digraph { dpi=100000; a }").status, Status::InvalidInput);
    let huge = render("digraph { size=\"1000000,1000000!\"; a -> b }", &options(0)).expect_err("size");
    assert_eq!(huge.status, Status::LimitExceeded);
    let mut short = options(0);
    short.maximum_length = 10;
    assert_eq!(render("digraph { a -> b }", &short).expect_err("length").status, Status::LimitExceeded);
}

#[test]
fn files_are_never_opened() {
    // Even an attribute the validation doesn't know couldn't open a file: the port's server switch is on.
    let output = svg("digraph { a }");
    assert!(output.contains("<svg"));
    assert!(graphviz_pure_core::usershape::safefile("/etc/hosts").is_none());
}

#[test]
fn output_check_rejects_foreign_content() {
    let ok = "<svg width=\"10pt\" height=\"20pt\" xmlns=\"http://www.w3.org/2000/svg\"><g fill=\"url(#a)\"/></svg>";
    assert_eq!(check_output(ok), Ok((10.0, 20.0)));
    for bad in [
        "<svg width=\"1pt\" height=\"1pt\" xmlns:xlink=\"http://www.w3.org/1999/xlink\"><a xlink:href=\"x\"/></svg>",
        "<svg width=\"1pt\" height=\"1pt\"><image/></svg>",
        "<svg width=\"1pt\" height=\"1pt\"><g onload=\"x\"/></svg>",
        "<svg width=\"1pt\" height=\"1pt\"><g fill=\"url(https://x)\"/></svg>",
        "<?xml-stylesheet href=\"x\"?><svg width=\"1pt\" height=\"1pt\"/>",
        "<!DOCTYPE svg SYSTEM \"x\"><svg width=\"1pt\" height=\"1pt\"/>",
        "<svg width=\"0pt\" height=\"1pt\"/>",
    ] {
        assert!(check_output(bad).is_err(), "{bad}");
    }
}

#[test]
fn edges_left_out_of_the_drawing_are_reported() {
    // dot can't route a flat edge to a record port between adjacent nodes, and drops it.
    let dropped = render("digraph{node[shape=record]; a [label=\"<x> x|y\"]; {rank=same; a; c} b -> c; c->a:x}", &options(0)).unwrap();
    assert!(!dropped.svg.contains("<title>c&#45;&gt;a"), "the edge is still dropped: update this test");
    let reported: Vec<&str> = dropped.warnings.lines().filter(|line| line.contains("could not be drawn")).collect();
    assert_eq!(reported, ["Warning: the edge c -> a:x could not be drawn and is missing from the SVG"], "{}", dropped.warnings);
    let undirected = render("graph{node[shape=record]; a [label=\"<x> x|y\"]; {rank=same; a; c} c--a:x:n}", &options(0)).unwrap();
    assert!(undirected.warnings.contains("the edge c -- a:x:n could not be drawn"), "{}", undirected.warnings);

    // Edges that are drawn, or meant to be absent, aren't reported.
    for (source, engine) in [
        ("digraph{node[shape=record]; a [label=\"<x> x|y\"]; c->a:x}", 0),
        ("digraph{a->b [style=invis]; edge [style=\"dashed,invis\"]; b->c; c->d [id=\"mine\", style=solid]}", 0),
        ("strict digraph{a->b; a->b; a->a; a->a}", 0),
        ("digraph{concentrate=true; a->b; a->c; a->d; b->e; c->e; d->e}", 0),
        ("digraph{compound=true; subgraph cluster_x{a;b} a->c [lhead=cluster_x]; c->b [class=\"x\"]}", 0),
        ("graph{subgraph cluster_a{a; b} a--b; b--c; c--c}", 8),
        ("graph{layout=patchwork; subgraph cluster_a{a; b} a--b}", 0),
        ("graph{subgraph cluster_a{a; b} subgraph cluster_b{c} a--c; cluster_a--cluster_b; cluster_b--d}", 3),
        ("digraph{layers=\"x:y\"; a->b [layer=x]; b->c [layer=y]}", 0),
    ] {
        let output = render(source, &options(engine)).unwrap_or_else(|f| panic!("{source}: {f:?}"));
        assert!(!output.warnings.contains("could not be drawn"), "{source}: {}", output.warnings);
    }
    for engine in 1..=8 {
        let output = render("digraph{subgraph cluster_a{a; b} a->b; b->c; c->c; c->a [label=\"x\"]}", &options(engine)).unwrap();
        assert!(!output.warnings.contains("could not be drawn"), "engine {engine}: {}", output.warnings);
    }
}

#[test]
fn locate_prefers_assignments() {
    assert_eq!(locate("a URL\n b [URL=x]", "URL"), Some((2, 5)));
    assert_eq!(locate("x [\"URL\" = y]", "URL"), Some((1, 4)));
    assert_eq!(locate("MYURL=1", "URL"), None);
}

#[test]
fn unicode_survives() {
    let output = svg("digraph { label=\"Größe & Maß <Ü>\"; \"äöü\" -> \"日本語\" [label=\"→ λ\"] }");
    for text in ["Größe &amp; Maß &lt;Ü&gt;", "äöü", "日本語", "→ λ"] {
        assert!(output.contains(text), "{text}");
    }
}

#[test]
fn c_interface_round_trip() {
    let source = b"digraph { a -> b }";
    let options = crate::GVZRenderOptions { engine: 0, maximum_length: 1 << 20, maximum_nodes: 100, maximum_edges: 100, maximum_dimension: 16_384.0 };
    unsafe {
        let result = crate::gvz_render(source.as_ptr(), source.len(), &options);
        assert_eq!(crate::gvz_result_status(result), 0);
        let svg = std::slice::from_raw_parts(crate::gvz_result_svg(result), crate::gvz_result_svg_length(result));
        assert!(std::str::from_utf8(svg).unwrap().starts_with("<svg"));
        let (mut width, mut height) = (0.0, 0.0);
        crate::gvz_result_size(result, &mut width, &mut height);
        assert!(width > 0.0 && height > 0.0);
        crate::gvz_result_free(result);
        let bad = crate::gvz_render(b"digraph {".as_ptr(), 9, &options);
        assert_eq!(crate::gvz_result_status(bad), 1);
        let (mut line, mut column) = (0, 0);
        crate::gvz_result_position(bad, &mut line, &mut column);
        assert_eq!(line, 1);
        crate::gvz_result_free(bad);
        let none = crate::gvz_render(std::ptr::null(), 0, std::ptr::null());
        assert_eq!(crate::gvz_result_status(none), 4);
        crate::gvz_result_free(none);
        assert!(std::ffi::CStr::from_ptr(crate::gvz_version()).to_str().unwrap().contains("16.1.0"));
    }
}

/// Renders every example of `Examples/Catalog` with its layout engine, without warnings.
#[test]
fn catalog_examples_render_without_warnings() {
    let directory = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../Examples/Catalog");
    let manifest = std::fs::read_to_string(directory.join("catalog.json")).unwrap();
    let value = |line: &str, key: &str| -> Option<String> {
        let rest = line.trim().strip_prefix(&format!("\"{key}\": \""))?;
        Some(rest[..rest.find('"')?].to_string())
    };
    let mut file = None;
    let mut count = 0;
    for line in manifest.lines() {
        if let Some(path) = value(line, "file") {
            file = Some(path);
        } else if let Some(layout) = value(line, "layout") {
            let path = file.take().expect("an example's file comes before its layout");
            let engine = crate::render::ENGINES.iter().rposition(|name| *name == layout).expect("a known layout") as u32;
            let source = std::fs::read_to_string(directory.join(&path)).unwrap();
            let output = render(&source, &options(engine)).unwrap_or_else(|failure| panic!("{path}: {failure:?}"));
            assert!(output.warnings.is_empty(), "{path}: {}", output.warnings);
            assert!(output.width > 10.0 && output.height > 10.0, "{path}");
            count += 1;
        }
    }
    assert_eq!(count, manifest.matches("\"file\":").count(), "every example has a layout");
    assert!(count >= 45);
}

#[test]
fn layout_shares_input_policy_and_keeps_svg_separate() {
    let output = crate::render::layout(FLOW, &options(1)).unwrap();
    assert!(output.svg.is_empty());
    assert!(output.layout_json.trim_start().starts_with('{'));
    for key in ["\"bb\"", "\"objects\"", "\"pos\"", "\"edges\""] {
        assert!(output.layout_json.contains(key), "missing {key}");
    }
    assert!(render(FLOW, &options(1)).unwrap().layout_json.is_empty());
    for bad in ["digraph { a [image=\"logo.png\"] }", "digraph {", "graph {} graph {}"] {
        assert_eq!(crate::render::layout(bad, &options(1)).unwrap_err().status, Status::InvalidInput);
    }
    let mut tiny = options(1);
    tiny.limits.maximum_nodes = 1;
    assert_eq!(crate::render::layout(FLOW, &tiny).unwrap_err().status, Status::LimitExceeded);
}

#[test]
fn layout_bytes_live_until_the_result_is_freed() {
    let options = crate::GVZRenderOptions {
        engine: 1, maximum_length: 4096, maximum_nodes: 100,
        maximum_edges: 100, maximum_dimension: 16384.0,
    };
    unsafe {
        let result = crate::gvz_layout(FLOW.as_ptr(), FLOW.len(), &options);
        assert_eq!(crate::gvz_result_status(result), Status::Ok as u32);
        assert_eq!(crate::gvz_result_svg_length(result), 0);
        let count = crate::gvz_result_layout_json_length(result);
        assert!(count > 0);
        let bytes = std::slice::from_raw_parts(crate::gvz_result_layout_json(result), count);
        assert!(std::str::from_utf8(bytes).unwrap().contains("\"pos\""));
        crate::gvz_result_free(result);
    }
}
