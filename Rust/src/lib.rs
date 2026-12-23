// SPDX-License-Identifier: Apache-2.0
//! C bridge of Swift-GraphViz. See `include/CGraphVizBridge/graphviz_bridge.h`.
//!
//! Input buffers are borrowed only for the duration of a call. Every returned
//! object is owned by Rust and released with its matching `*_free` function.
//! Every entry point catches panics, so no unwinding crosses the C boundary.

mod geometry;
mod render;
mod validate;

#[cfg(test)]
mod tests;

use std::ffi::c_char;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::slice;

use render::{Failure, Options, Status};
use validate::Limits;

/// Render options, mirrored by `GVZRenderOptions` in the C header.
#[repr(C)]
#[derive(Clone, Copy)]
pub struct GVZRenderOptions {
    pub engine: u32,
    pub maximum_length: u64,
    pub maximum_nodes: u32,
    pub maximum_edges: u32,
    pub maximum_dimension: f64,
}

/// The outcome of one render or layout call.
pub struct GVZResult {
    status: Status,
    svg: Vec<u8>,
    layout_json: Vec<u8>,
    message: Vec<u8>,
    warnings: Vec<u8>,
    line: u32,
    column: u32,
    width: f64,
    height: f64,
}

impl GVZResult {
    fn failure(failure: Failure) -> Self {
        Self {
            status: failure.status,
            svg: Vec::new(),
            layout_json: Vec::new(),
            message: failure.message.into_bytes(),
            warnings: Vec::new(),
            line: failure.line,
            column: failure.column,
            width: 0.0,
            height: 0.0,
        }
    }
}

fn panic_message(payload: Box<dyn std::any::Any + Send>) -> String {
    payload
        .downcast_ref::<&str>()
        .map(|s| s.to_string())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "unknown panic".into())
}

/// The Graphviz version the bundled port reproduces, and the port's version.
static VERSION: &[u8] = b"graphviz 16.1.0 (graphviz-pure 1.2.0)\0";

#[unsafe(no_mangle)]
pub extern "C" fn gvz_version() -> *const c_char {
    VERSION.as_ptr().cast()
}

/// Renders UTF-8 DOT source to SVG.
///
/// # Safety
/// `source` must be null or point to `length` readable bytes; `options` must be null or valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gvz_render(source: *const u8, length: usize, options: *const GVZRenderOptions) -> *mut GVZResult {
    unsafe { invoke(source, length, options, render::render) }
}

/// Lays UTF-8 DOT source out and returns checked geometry as JSON for the Swift decoder.
///
/// # Safety
/// The same buffer and options requirements as `gvz_render` apply.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gvz_layout(source: *const u8, length: usize, options: *const GVZRenderOptions) -> *mut GVZResult {
    unsafe { invoke(source, length, options, render::layout) }
}

unsafe fn invoke(
    source: *const u8,
    length: usize,
    options: *const GVZRenderOptions,
    operation: fn(&str, &Options) -> Result<render::Output, Failure>,
) -> *mut GVZResult {
    let bytes = if source.is_null() || length == 0 { &[][..] } else { unsafe { slice::from_raw_parts(source, length) } };
    let options = if options.is_null() { None } else { Some(unsafe { *options }) };
    let result = catch_unwind(AssertUnwindSafe(|| {
        let Some(options) = options else {
            return GVZResult::failure(Failure { status: Status::Internal, message: "missing options".into(), line: 0, column: 0 });
        };
        let Ok(text) = std::str::from_utf8(bytes) else {
            return GVZResult::failure(Failure { status: Status::InvalidInput, message: "The source is not UTF-8".into(), line: 0, column: 0 });
        };
        let options = Options {
            engine: options.engine,
            maximum_length: usize::try_from(options.maximum_length).unwrap_or(usize::MAX),
            limits: Limits { maximum_nodes: options.maximum_nodes as usize, maximum_edges: options.maximum_edges as usize },
            maximum_dimension: options.maximum_dimension,
        };
        match operation(text, &options) {
            Ok(output) => GVZResult {
                status: Status::Ok,
                svg: output.svg.into_bytes(),
                layout_json: output.layout_json.into_bytes(),
                message: Vec::new(),
                warnings: output.warnings.into_bytes(),
                line: 0,
                column: 0,
                width: output.width,
                height: output.height,
            },
            Err(failure) => GVZResult::failure(failure),
        }
    }))
    .unwrap_or_else(|payload| {
        GVZResult::failure(Failure { status: Status::Internal, message: format!("panic: {}", panic_message(payload)), line: 0, column: 0 })
    });
    Box::into_raw(Box::new(result))
}

/// # Safety
/// `result` must come from `gvz_render` or `gvz_layout`.
unsafe fn result<'a>(result: *const GVZResult) -> Option<&'a GVZResult> {
    unsafe { result.as_ref() }
}

/// # Safety
/// `value` must come from `gvz_render` or `gvz_layout` and not be freed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gvz_result_status(value: *const GVZResult) -> u32 {
    unsafe { result(value) }.map_or(Status::Internal as u32, |r| r.status as u32)
}

/// # Safety
/// `value` must come from `gvz_render` or `gvz_layout` and not be freed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gvz_result_layout_json(value: *const GVZResult) -> *const u8 {
    unsafe { result(value) }.map_or(std::ptr::null(), |r| r.layout_json.as_ptr())
}

/// # Safety
/// `value` must come from `gvz_render` or `gvz_layout` and be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gvz_result_layout_json_length(value: *const GVZResult) -> usize {
    unsafe { result(value) }.map_or(0, |r| r.layout_json.len())
}

/// # Safety
/// `value` must come from `gvz_render` or `gvz_layout` and be live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gvz_result_svg(value: *const GVZResult) -> *const u8 {
    unsafe { result(value) }.map_or(std::ptr::null(), |r| r.svg.as_ptr())
}

/// # Safety
/// `value` must come from `gvz_render` or `gvz_layout` and not be freed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gvz_result_svg_length(value: *const GVZResult) -> usize {
    unsafe { result(value) }.map_or(0, |r| r.svg.len())
}

/// # Safety
/// `value` must come from `gvz_render` or `gvz_layout` and not be freed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gvz_result_message(value: *const GVZResult) -> *const u8 {
    unsafe { result(value) }.map_or(std::ptr::null(), |r| r.message.as_ptr())
}

/// # Safety
/// `value` must come from `gvz_render` or `gvz_layout` and not be freed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gvz_result_message_length(value: *const GVZResult) -> usize {
    unsafe { result(value) }.map_or(0, |r| r.message.len())
}

/// # Safety
/// `value` must come from `gvz_render` or `gvz_layout` and not be freed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gvz_result_warnings(value: *const GVZResult) -> *const u8 {
    unsafe { result(value) }.map_or(std::ptr::null(), |r| r.warnings.as_ptr())
}

/// # Safety
/// `value` must come from `gvz_render` or `gvz_layout` and not be freed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gvz_result_warnings_length(value: *const GVZResult) -> usize {
    unsafe { result(value) }.map_or(0, |r| r.warnings.len())
}

/// The 1-based line and column of the problem, or 0 when unknown.
///
/// # Safety
/// `value` must come from `gvz_render` or `gvz_layout` and not be freed; `line` and `column` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gvz_result_position(value: *const GVZResult, line: *mut u32, column: *mut u32) {
    let (l, c) = unsafe { result(value) }.map_or((0, 0), |r| (r.line, r.column));
    unsafe {
        if let Some(line) = line.as_mut() { *line = l; }
        if let Some(column) = column.as_mut() { *column = c; }
    }
}

/// The drawing's size in points.
///
/// # Safety
/// `value` must come from `gvz_render` or `gvz_layout` and not be freed; `width` and `height` must be valid.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gvz_result_size(value: *const GVZResult, width: *mut f64, height: *mut f64) {
    let (w, h) = unsafe { result(value) }.map_or((0.0, 0.0), |r| (r.width, r.height));
    unsafe {
        if let Some(width) = width.as_mut() { *width = w; }
        if let Some(height) = height.as_mut() { *height = h; }
    }
}

/// # Safety
/// `value` must come from `gvz_render` or `gvz_layout` and not be freed before.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gvz_result_free(value: *mut GVZResult) {
    if !value.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| drop(unsafe { Box::from_raw(value) })));
    }
}
