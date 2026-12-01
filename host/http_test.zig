//! **THE HTTP LAYER'S TESTS**, with the app linked: a server on a port of
//! its own in this process, on its own task, against a temporary data
//! root, and clients that speak HTTP by hand. Each refusal the host makes
//! before the Roc is asked, and the Roc's own answers through the host.

const std = @import("std");

/// **THE TESTS PLANT FAILURES, AND EACH LOGS A WARNING**: the tests check
/// every answer themselves, so only errors are logged while they run.
pub const std_options: std.Options = .{ .log_level = .err };
const Io = std.Io;
const http = @import("http.zig");
const files = @import("file_primitives.zig");
const folder_watch = @import("folder_watch.zig");
const sign_in = @import("sign_in_primitives.zig");

const io = std.testing.io;
const gpa = std.testing.allocator;
const testing = std.testing;

const RunResult = @typeInfo(@TypeOf(http.Server.run)).@"fn".return_type.?;

/// A server on its own task, on a free port, its data a test's folder.
pub const Running = struct {
    server: http.Server,
    run: Io.Future(RunResult),
    data: testing.TmpDir,
    root: files.DataRoot,

    pub fn start(limits: http.Limits) !*Running {
        return start_on(limits, gpa);
    }

    /// A server whose own allocations are `server_gpa`'s.
    pub fn start_on(limits: http.Limits, server_gpa: std.mem.Allocator) !*Running {
        const r = try gpa.create(Running);
        errdefer gpa.destroy(r);
        r.data = testing.tmpDir(.{});
        errdefer r.data.cleanup();
        r.root = .{ .io = io, .dir = r.data.dir };
        r.server = try .listen(io, server_gpa, .{ .port = 0, .limits = limits, .root = &r.root });
        r.run = try io.concurrent(http.Server.run, .{&r.server});
        try sign_in_steve(r);
        return r;
    }

    pub fn stop(r: *Running) void {
        r.server.stop();
        r.run.await(io) catch |e| std.debug.print("the server's run: {t}\n", .{e});
        r.data.cleanup();
        gpa.destroy(r);
    }
};

/// `request` on a connection of its own, and everything sent back.
pub fn exchange(arena: std.mem.Allocator, port: u16, request: []const u8) ![]u8 {
    const addr: Io.net.IpAddress = try .parse("127.0.0.1", port);
    const connection = try addr.connect(io, .{ .mode = .stream });
    defer connection.close(io);
    var w = connection.writer(io, &.{});
    try w.interface.writeAll(request);
    var buf: [4096]u8 = undefined;
    var r = connection.reader(io, &buf);
    return r.interface.allocRemaining(arena, .limited(4 * 1024 * 1024));
}

/// The cookie header that signs Steve in to the server the test runs, as
/// the app reads a session (app/Session.roc): his id, the second it was
/// signed at and its HMAC under the server's secret, over those and his
/// password file's hash. The tests run one at a time, so the running
/// server's is the one here.
var steve_cookie_buf: [256]u8 = undefined;
var steve_cookie: []const u8 = "";

/// Steve signed in to `r`'s server: a password file, which a session needs
/// its human to have, and a session signed now over it. A test that
/// rewrites the file ends that session.
fn sign_in_steve(r: *Running) !void {
    const password_hash = "a hash the tests never check";
    try r.data.dir.writeFile(io, .{ .sub_path = "auth/1/password", .data = password_hash });
    const now = files.current_utc_seconds_since_epoch(io);
    var signed_buf: [64]u8 = undefined;
    const signed = try std.fmt.bufPrint(&signed_buf, "1\n{d}\n" ++ password_hash, .{now});
    const mac = sign_in.hmac_sha256(r.server.secret.slice(), signed);
    var mac_text: [64]u8 = undefined;
    const b64 = std.base64.url_safe_no_pad.Encoder;
    steve_cookie = try std.fmt.bufPrint(&steve_cookie_buf, "cookie: __Host-gopher_auth=MQ.{d}.{s}\r\n", .{ now, b64.encode(&mac_text, &mac) });
}

/// A request to the server at `port`, by Steve: `line`, its request line,
/// then the Host that names this server (the app refuses any other,
/// app/RequestOrigin.roc) and Steve's session, then `rest`, the other
/// headers, the empty line and any body.
fn ours(a: std.mem.Allocator, port: u16, comptime line: []const u8, comptime rest: []const u8) ![]const u8 {
    return std.fmt.allocPrint(a, line ++ "\r\nhost: 127.0.0.1:{d}\r\n{s}" ++ rest, .{ port, steve_cookie });
}

fn status(bytes: []const u8) !u16 {
    if (!std.mem.startsWith(u8, bytes, "HTTP/1.1 ") or bytes.len < 12) return error.NotAResponse;
    return std.fmt.parseInt(u16, bytes[9..12], 10);
}

/// The status of an answer the host made itself, which says `nosniff` as
/// every answer of the app's does.
fn host_status(bytes: []const u8) !u16 {
    if (!has(bytes, "\r\nx-content-type-options: nosniff\r\n")) return error.TestHostAnswerSniffable;
    return status(bytes);
}

fn has(haystack: []const u8, needle: []const u8) bool {
    return std.mem.indexOf(u8, haystack, needle) != null;
}

test "a server with no GitHub settings has no link on its sign-in page, and answers GitHub's routes with a 404, by any method" {
    const r = try Running.start(.{});
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    const login = try exchange(a, port, try ours(a, port, "GET /login HTTP/1.1", "\r\n"));
    try testing.expectEqual(200, try status(login));
    try testing.expect(!has(login, "github"));
    const requests = [_][]const u8{
        try ours(a, port, "GET /login/github/start HTTP/1.1", "\r\n"),
        try ours(a, port, "GET /login/github?code=good&state=x HTTP/1.1", "\r\n"),
        try ours(a, port, "POST /login/github/start HTTP/1.1", "content-length: 0\r\n\r\n"),
        try ours(a, port, "POST /login/github HTTP/1.1", "content-length: 0\r\n\r\n"),
        try ours(a, port, "PUT /login/github HTTP/1.1", "content-length: 0\r\n\r\n"),
    };
    for (requests) |request| try testing.expectEqual(404, try status(try exchange(a, port, request)));
}

test "the Roc routes: no such path is its 404, another method its 405, and each answer closes" {
    const r = try Running.start(.{});
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    const nowhere = try exchange(a, port, try ours(a, port, "GET /nowhere HTTP/1.1", "\r\n"));
    try testing.expectEqual(404, try status(nowhere));
    try testing.expect(has(nowhere, "connection: close"));
    try testing.expect(has(nowhere, "content-type: text/html; charset=utf-8"));
    const put = try exchange(a, port, try ours(a, port, "PUT /chat/dm/1_1/plans HTTP/1.1", "content-length: 0\r\n\r\n"));
    try testing.expectEqual(405, try status(put));
    try testing.expect(has(put, "allow: GET, POST"));
    // The transcript of a conversation with none yet: the Roc's 404, through the host.
    const missing = try exchange(a, port, try ours(a, port, "GET /chat/dm/1_1/plans/raw?x=1 HTTP/1.1", "\r\n"));
    // Another Host: the Roc's 403, through the host.
    const foreign = try exchange(a, port, "GET /chat/dm/1_1/plans HTTP/1.1\r\nhost: x\r\n\r\n");
    try testing.expectEqual(403, try status(foreign));
    try testing.expectEqual(404, try status(missing));
    try testing.expect(has(missing, "No such conversation: /chat/dm/1_1/plans"));
}

/// The app's caps on a body (app/main.roc's allowances): a form's, and an
/// upload's, an image of 10 MiB and 64 KiB for its form.
const form_most = 64 * 1024;
const upload_most = 10 * 1024 * 1024 + 64 * 1024;

test "a body over the app's cap is a 413, one at it is read; a head over the cap is a 431" {
    const r = try Running.start(.{});
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    // Refused by its length alone, its body never sent.
    const over = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", std.fmt.comptimePrint("content-length: {d}\r\n\r\n", .{form_most + 1})));
    try testing.expectEqual(413, try host_status(over));
    // At the cap: read, and the Roc refuses the form (no `markdown`).
    const at = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", std.fmt.comptimePrint("content-length: {d}\r\n\r\n", .{form_most}) ++ @as([form_most]u8, @splat('m'))));
    try testing.expectEqual(400, try status(at));
    try testing.expect(has(at, "The form has no field `markdown`."));
    const head = try exchange(a, port, "GET / HTTP/1.1\r\nx-big: " ++ @as([http.head_most]u8, @splat('h')) ++ "\r\n\r\n");
    try testing.expectEqual(431, try host_status(head));
}

test "an upload's own cap: a routed upload at it reaches the Roc; past it, a 413; past a form's cap, a 413 for a message, a PUT, and a path ending /upload that is no conversation's" {
    const r = try Running.start(.{});
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    const at_most = try a.alloc(u8, upload_most);
    @memset(at_most, 'u');
    // Read whole, and the Roc refuses it as no form of one file.
    const upload = try exchange(a, port, try std.fmt.allocPrint(a, "POST /chat/dm/1_1/plans/upload HTTP/1.1\r\nhost: 127.0.0.1:{d}\r\n{s}content-length: {d}\r\n\r\n{s}", .{ port, steve_cookie, upload_most, at_most }));
    try testing.expectEqual(400, try status(upload));
    try testing.expect(has(upload, "no file"));
    // Each refused by its length alone, its body never sent.
    const past_form = std.fmt.comptimePrint("content-length: {d}\r\n\r\n", .{form_most + 1});
    const over = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans/upload HTTP/1.1", std.fmt.comptimePrint("content-length: {d}\r\n\r\n", .{upload_most + 1})));
    try testing.expectEqual(413, try host_status(over));
    const message = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", past_form));
    try testing.expectEqual(413, try host_status(message));
    const put = try exchange(a, port, try ours(a, port, "PUT /chat/dm/1_1/plans/upload HTTP/1.1", past_form));
    try testing.expectEqual(413, try host_status(put));
    const unrouted = try exchange(a, port, try ours(a, port, "POST /x/upload HTTP/1.1", past_form));
    try testing.expectEqual(413, try host_status(unrouted));
}

test "a request from elsewhere is refused from its head, its body never waited for; one from here waits for its body" {
    const r = try Running.start(.{ .read_ms = 2_000 });
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    // A head whose body never comes: a page elsewhere, then this server's.
    const began = Io.Clock.now(.awake, io);
    const foreign = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans/upload HTTP/1.1", "origin: http://evil.example\r\ncontent-length: 1000\r\n\r\n"));
    try testing.expectEqual(403, try status(foreign));
    try testing.expect(has(foreign, "another origin"));
    try testing.expect(has(foreign, "cross-origin-resource-policy: same-origin"));
    try testing.expect(began.untilNow(io, .awake).toMilliseconds() < 1_000);
    const rebound = try exchange(a, port, "POST /chat/dm/1_1/plans HTTP/1.1\r\nhost: rebound.example\r\ncontent-length: 1000\r\n\r\n");
    try testing.expectEqual(403, try status(rebound));
    const own = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", "origin: http://127.0.0.1:0\r\ncontent-length: 1000\r\n\r\n"));
    try testing.expectEqual(403, try status(own));
    const here = try exchange(a, port, try std.fmt.allocPrint(a, "POST /chat/dm/1_1/plans HTTP/1.1\r\nhost: 127.0.0.1:{d}\r\norigin: http://127.0.0.1:{d}\r\ncontent-length: 1000\r\n\r\n", .{ port, port }));
    try testing.expectEqual(408, try host_status(here));
}

test "the body bytes in flight are capped across connections: past the cap a 503, its body unread; at it, read; once answered, given back" {
    const r = try Running.start(.{ .body_bytes_in_flight_most = 100 });
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    // A message of 60 bytes, held part sent.
    const held_form = "markdown=" ++ @as([51]u8, @splat('h'));
    const addr: Io.net.IpAddress = try .parse("127.0.0.1", port);
    const held = try addr.connect(io, .{ .mode = .stream });
    defer held.close(io);
    var w = held.writer(io, &.{});
    try w.interface.writeAll(try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", "content-length: 60\r\n\r\n" ++ held_form[0..9]));
    try wait_until_in_flight(r, 60);
    const sixty = "markdown=" ++ @as([51]u8, @splat('s'));
    const busy = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", "content-length: 60\r\n\r\n" ++ sixty));
    try testing.expectEqual(503, try host_status(busy));
    const forty = "markdown=" ++ @as([31]u8, @splat('f'));
    const fits = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", "content-length: 40\r\n\r\n" ++ forty));
    try testing.expectEqual(303, try status(fits));
    try w.interface.writeAll(held_form[9..]);
    var buf: [4096]u8 = undefined;
    var rd = held.reader(io, &buf);
    try testing.expectEqual(303, try status(try rd.interface.allocRemaining(a, .limited(64 * 1024))));
    try wait_until_in_flight(r, 0);
    const after = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", "content-length: 60\r\n\r\n" ++ sixty));
    try testing.expectEqual(303, try status(after));
}

/// Waits, at most 2 s, for the server's body bytes in flight to be `n`.
fn wait_until_in_flight(r: *Running, n: usize) !void {
    for (0..200) |_| {
        if (r.server.body_bytes_in_flight.load(.monotonic) == n) return;
        try Io.Clock.Duration.sleep(.{ .clock = .awake, .raw = .fromMilliseconds(10) }, io);
    }
    return error.TestInFlightNeverReached;
}

test "an upload's body has its own time: one that pauses past the read's time is read whole; a message's is a 408" {
    const r = try Running.start(.{ .read_ms = 200 });
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    const upload = try paused(a, port, try ours(a, port, "POST /chat/dm/1_1/plans/upload HTTP/1.1", "content-length: 9\r\n\r\nupl"), "oaded!");
    try testing.expectEqual(400, try status(upload));
    const message = try paused(a, port, try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", "content-length: 9\r\n\r\nmar"), "kdown=");
    try testing.expectEqual(408, try host_status(message));
}

/// `first` on a connection of its own, then a pause of 400 ms, then `rest`,
/// and everything sent back.
fn paused(arena: std.mem.Allocator, port: u16, first: []const u8, rest: []const u8) ![]u8 {
    const addr: Io.net.IpAddress = try .parse("127.0.0.1", port);
    const connection = try addr.connect(io, .{ .mode = .stream });
    defer connection.close(io);
    var w = connection.writer(io, &.{});
    try w.interface.writeAll(first);
    try Io.Clock.Duration.sleep(.{ .clock = .awake, .raw = .fromMilliseconds(400) }, io);
    w.interface.writeAll(rest) catch {};
    var buf: [4096]u8 = undefined;
    var r = connection.reader(io, &buf);
    return r.interface.allocRemaining(arena, .limited(4 * 1024 * 1024));
}

test "a request too slow is a 408, and the server serves the next" {
    const r = try Running.start(.{ .read_ms = 100 });
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    // A head never finished.
    const slow_head = try exchange(a, port, "GET /nowhere HTTP/1.1\r\nhost: x\r\n");
    try testing.expectEqual(408, try host_status(slow_head));
    // A body shorter than its length says.
    const slow_body = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", "content-length: 20\r\n\r\nmarkdown=x"));
    try testing.expectEqual(408, try host_status(slow_body));
    const next = try exchange(a, port, try ours(a, port, "GET /nowhere HTTP/1.1", "\r\n"));
    try testing.expectEqual(404, try status(next));
}

test "a reader that stalls past the write time is cut off, its connection and its answer let go; a download has the app's grace more, and is read whole" {
    var counting: Counting = .{ .child = gpa };
    const r = try Running.start_on(.{ .write_ms = 300 }, counting.allocator());
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    // A transcript of about 10 MB, more than the socket's buffers take
    // while the reader reads nothing.
    var transcript: std.ArrayList(u8) = .empty;
    for (1..2_500 + 1) |n| try transcript.print(a, "-------------\nMSG_plans_{d}\nfrom: Steve\ndate: 2026-11-02T18:02:11Z\n\n{s}\n\n", .{ n, @as([4000]u8, @splat('x')) });
    try r.data.dir.createDirPath(io, "chat/dm/1_1/plans");
    try r.data.dir.writeFile(io, .{ .sub_path = "chat/dm/1_1/plans/transcript", .data = transcript.items });

    // Its `/raw` has the write's own time: the reader stalls past it, the
    // server cuts it off and lets go of the answer while the reader still
    // holds its side open, and what reaches it is short of the whole.
    const raw = try Stalled.open(a, port, "GET /chat/dm/1_1/plans/raw HTTP/1.1");
    defer raw.connection.close(io);
    try wait_until_held(&counting, .above, transcript.items.len);
    try wait_until_held(&counting, .below, 64 * 1024);
    const cut = try raw.read_what_came(a);
    try testing.expectEqual(200, try status(cut.bytes));
    try testing.expect(cut.body_len < cut.content_length and cut.content_length == transcript.items.len);

    // Its download has the app's grace more: the same stall, past the
    // write's own time, and the whole archive comes once the reader reads.
    const download = try Stalled.open(a, port, "GET /chat/dm/1_1/plans/download HTTP/1.1");
    defer download.connection.close(io);
    try Io.Clock.Duration.sleep(.{ .clock = .awake, .raw = .fromMilliseconds(1_000) }, io);
    try testing.expect(counting.held.load(.monotonic) > transcript.items.len);
    const whole = try download.read_what_came(a);
    try testing.expectEqual(200, try status(whole.bytes));
    try testing.expect(has(whole.bytes, "content-type: application/gzip"));
    try testing.expect(whole.body_len == whole.content_length and whole.content_length > transcript.items.len);
}

/// A GET by Steve whose answer is not read until `read_what_came`.
const Stalled = struct {
    connection: Io.net.Stream,

    fn open(a: std.mem.Allocator, port: u16, comptime line: []const u8) !Stalled {
        const addr: Io.net.IpAddress = try .parse("127.0.0.1", port);
        const connection = try addr.connect(io, .{ .mode = .stream });
        errdefer connection.close(io);
        var w = connection.writer(io, &.{});
        try w.interface.writeAll(try ours(a, port, line, "\r\n"));
        return .{ .connection = connection };
    }

    /// Everything the server sent, to its end or its cut, with the body's
    /// stated length and how much of it came.
    fn read_what_came(s: Stalled, a: std.mem.Allocator) !struct { bytes: []const u8, content_length: usize, body_len: usize } {
        var got: std.ArrayList(u8) = .empty;
        var buf: [64 * 1024]u8 = undefined;
        var r = s.connection.reader(io, &.{});
        while (true) {
            const n = r.interface.readSliceShort(&buf) catch break;
            if (n == 0) break;
            try got.appendSlice(a, buf[0..n]);
        }
        const head_end = (std.mem.indexOf(u8, got.items, "\r\n\r\n") orelse return error.NotAResponse) + 4;
        const marker = "content-length: ";
        const at = (std.mem.indexOf(u8, got.items[0..head_end], marker) orelse return error.NoContentLength) + marker.len;
        const digits_end = std.mem.indexOfScalarPos(u8, got.items, at, '\r') orelse return error.NoContentLength;
        return .{
            .bytes = got.items,
            .content_length = try std.fmt.parseInt(usize, got.items[at..digits_end], 10),
            .body_len = got.items.len - head_end,
        };
    }
};

/// Waits at most 5 s for the server to hold more, or fewer, than `n` bytes.
fn wait_until_held(counting: *Counting, side: enum { above, below }, n: usize) !void {
    for (0..500) |_| {
        const held = counting.held.load(.monotonic);
        if (switch (side) {
            .above => held > n,
            .below => held < n,
        }) return;
        try Io.Clock.Duration.sleep(.{ .clock = .awake, .raw = .fromMilliseconds(10) }, io);
    }
    return error.TestServerStillHolds;
}

test "a refused client that never closes holds its own connection, not the server" {
    const r = try Running.start(.{ .write_ms = 5_000, .linger_ms = 1_000 });
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    const addr: Io.net.IpAddress = try .parse("127.0.0.1", port);
    const held = try addr.connect(io, .{ .mode = .stream });
    defer held.close(io);
    var w = held.writer(io, &.{});
    try w.interface.writeAll(try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", std.fmt.comptimePrint("content-length: {d}\r\n\r\n", .{form_most + 1})));
    var buf: [4096]u8 = undefined;
    var rd = held.reader(io, &buf);
    // The refusal, read to the server's shut of its side; this side stays open.
    try testing.expectEqual(413, try host_status(try rd.interface.allocRemaining(a, .limited(64 * 1024))));
    const began = Io.Clock.now(.awake, io);
    const next = try exchange(a, port, try ours(a, port, "GET /nowhere HTTP/1.1", "\r\n"));
    const waited = began.untilNow(io, .awake).toMilliseconds();
    try testing.expectEqual(404, try status(next));
    // Answered on its own task while the refused connection lingers.
    try testing.expect(waited < 500);
}

const a_client = "x-forwarded-for: 203.0.113.7\r\n";
const page_of = "GET /chat/dm/1_1/plans HTTP/1.1";
const message_of = "POST /chat/dm/1_1/plans HTTP/1.1";

/// A message's request with its head sent and its body held back. The
/// `100 Continue` says the server has read the head, so the request is
/// counted when `open` returns.
const HeldRequest = struct {
    connection: Io.net.Stream,

    fn open(a: std.mem.Allocator, port: u16, comptime more: []const u8) !HeldRequest {
        const addr: Io.net.IpAddress = try .parse("127.0.0.1", port);
        const connection = try addr.connect(io, .{ .mode = .stream });
        errdefer connection.close(io);
        var w = connection.writer(io, &.{});
        try w.interface.writeAll(try ours(a, port, message_of, more ++ "expect: 100-continue\r\ncontent-length: 10\r\n\r\n"));
        var buf: [256]u8 = undefined;
        var r = connection.reader(io, &buf);
        const line = try r.interface.takeDelimiterInclusive('\n');
        try testing.expectEqualStrings("HTTP/1.1 100 Continue\r\n", line);
        return .{ .connection = connection };
    }

    /// The body sent, and the answer's status, the connection closed.
    fn finish(h: HeldRequest, a: std.mem.Allocator) !u16 {
        defer h.connection.close(io);
        var w = h.connection.writer(io, &.{});
        try w.interface.writeAll("markdown=x");
        var buf: [4096]u8 = undefined;
        var r = h.connection.reader(io, &buf);
        // What is left of the `100 Continue`, its blank line, comes first.
        const bytes = try r.interface.allocRemaining(a, .limited(64 * 1024));
        return status(bytes[std.mem.indexOf(u8, bytes, "HTTP/1.1 ") orelse return error.NotAResponse ..]);
    }
};

/// The status of a page's GET as `a_client`, once it stops being `refused`,
/// waiting at most 2 s: for a count let go by another task.
fn page_status_once_not(a: std.mem.Allocator, port: u16, refused: u16) !u16 {
    for (0..200) |_| {
        const got = try status(try exchange(a, port, try ours(a, port, page_of, a_client ++ "\r\n")));
        if (got != refused) return got;
        try Io.Clock.Duration.sleep(.{ .clock = .awake, .raw = .fromMilliseconds(10) }, io);
    }
    return refused;
}

test "a client at its cap is served, one past it is a 429 before the app is asked, and another client, or a request with no X-Forwarded-For, is served meanwhile" {
    const r = try Running.start(.{ .requests_per_client_most = 2 });
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    const first = try HeldRequest.open(a, port, a_client);
    // The header's name in another case is the same client.
    const second = try HeldRequest.open(a, port, "X-Forwarded-For: 203.0.113.7\r\n");
    const past = try exchange(a, port, try ours(a, port, page_of, a_client ++ "\r\n"));
    try testing.expectEqual(429, try host_status(past));
    try testing.expect(has(past, "too many requests at once"));
    // Refused from its head: a stranger's Host would be the app's 403.
    try testing.expectEqual(429, try host_status(try exchange(a, port, try std.fmt.allocPrint(a, page_of ++ "\r\nhost: evil.example\r\n" ++ a_client ++ "\r\n", .{}))));
    try testing.expectEqual(200, try status(try exchange(a, port, try ours(a, port, page_of, "x-forwarded-for: 203.0.113.8\r\n\r\n"))));
    try testing.expectEqual(200, try status(try exchange(a, port, try ours(a, port, page_of, "\r\n"))));
    // A request with no such header takes none of a client's room.
    var uncounted: [3]HeldRequest = undefined;
    for (&uncounted) |*h| h.* = try HeldRequest.open(a, port, "");
    defer for (uncounted) |h| h.connection.close(io);
    try testing.expectEqual(303, try first.finish(a));
    try testing.expectEqual(200, try status(try exchange(a, port, try ours(a, port, page_of, a_client ++ "\r\n"))));
    try testing.expectEqual(303, try second.finish(a));
    try testing.expectEqual(0, r.server.client_requests.in_flight.count());
}

test "a client's count is given back on every way out: answered, refused by the app, too large, too slow, no room for its body, gone, and its stream ended" {
    const r = try Running.start(.{ .requests_per_client_most = 1, .read_ms = 200, .stream_most_ms = 300, .body_bytes_in_flight_most = 20 });
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    // A whole answer's close comes after its count is back, so the next
    // request is served at once.
    try testing.expectEqual(303, try status(try exchange(a, port, try ours(a, port, message_of, a_client ++ "content-length: 10\r\n\r\nmarkdown=x"))));
    try testing.expectEqual(200, try status(try exchange(a, port, try ours(a, port, page_of, a_client ++ "\r\n"))));
    try testing.expectEqual(404, try status(try exchange(a, port, try ours(a, port, "GET /no/such/path HTTP/1.1", a_client ++ "\r\n"))));
    // A refusal's count is back when its linger ends, just after the client
    // has read it.
    try testing.expectEqual(403, try status(try exchange(a, port, try std.fmt.allocPrint(a, page_of ++ "\r\nhost: evil.example\r\n" ++ a_client ++ "\r\n", .{}))));
    try testing.expectEqual(200, try page_status_once_not(a, port, 429));
    try testing.expectEqual(413, try host_status(try exchange(a, port, try ours(a, port, message_of, a_client ++ "content-length: 100000\r\n\r\n"))));
    try testing.expectEqual(200, try page_status_once_not(a, port, 429));
    try testing.expectEqual(503, try host_status(try exchange(a, port, try ours(a, port, message_of, a_client ++ "content-length: 21\r\n\r\n"))));
    try testing.expectEqual(200, try page_status_once_not(a, port, 429));
    try testing.expectEqual(408, try host_status(try exchange(a, port, try ours(a, port, message_of, a_client ++ "content-length: 10\r\n\r\nmark"))));
    try testing.expectEqual(200, try page_status_once_not(a, port, 429));

    const gone = try HeldRequest.open(a, port, a_client);
    gone.connection.close(io);
    try testing.expectEqual(200, try page_status_once_not(a, port, 429));

    var stream: HeldStream = undefined;
    try stream.open_with(a, port, "1", a_client);
    defer stream.connection.close(io);
    var watchdog = try io.concurrent(shut_after, .{ stream.connection, 3_000 });
    defer watchdog.cancel(io);
    try testing.expectEqual(429, try host_status(try exchange(a, port, try ours(a, port, page_of, a_client ++ "\r\n"))));
    while (try stream.line()) |_| {}
    try testing.expectEqual(200, try page_status_once_not(a, port, 429));
    try testing.expectEqual(0, r.server.client_requests.in_flight.count());
}

test "a stream held its longest is ended, so its client reconnects and is asked again who it is; one younger is held" {
    const r = try Running.start(.{ .stream_most_ms = 300 });
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    const started = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", "content-length: 10\r\n\r\nmarkdown=x"));
    try testing.expectEqual(303, try status(started));
    var stream: HeldStream = undefined;
    const began = Io.Clock.now(.awake, io);
    try stream.open(a, port, "1");
    defer stream.connection.close(io);
    // A stream never ended by the server is shut here, so the test fails
    // on its time rather than hang.
    var watchdog = try io.concurrent(shut_after, .{ stream.connection, 3_000 });
    defer watchdog.cancel(io);
    // Within its age a frame still comes.
    const posted = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", "content-length: 10\r\n\r\nmarkdown=y"));
    try testing.expectEqual(303, try status(posted));
    try testing.expectEqualStrings("id: 2\n", (try stream.line()).?);
    while (try stream.line()) |_| {}
    const held = began.untilNow(io, .awake).toMilliseconds();
    try testing.expect(held >= 300 and held < 2_000);
}

fn shut_after(connection: Io.net.Stream, ms: u32) void {
    Io.Clock.Duration.sleep(.{ .clock = .awake, .raw = .fromMilliseconds(ms) }, io) catch return;
    connection.shutdown(io, .both) catch {};
}

test "a public name is a stranger's when the server has no public origin" {
    const r = try Running.start(.{});
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    const public = try exchange(a, port, try std.fmt.allocPrint(a, "GET /chat/dm/1_1/plans HTTP/1.1\r\nhost: chat.example.test\r\norigin: https://chat.example.test\r\n{s}\r\n", .{steve_cookie}));
    try testing.expectEqual(403, try status(public));
    try testing.expect(has(public, "Host is not this server"));
}

test "it listens on 127.0.0.1 alone" {
    const r = try Running.start(.{});
    defer r.stop();
    var buf: [64]u8 = undefined;
    const said = try std.fmt.bufPrint(&buf, "{f}", .{r.server.listener.socket.address});
    try testing.expect(std.mem.startsWith(u8, said, "127.0.0.1:"));
}

test "a header with a CR, an LF or a NUL is never written" {
    try testing.expect(http.header_safe("text/html; charset=utf-8"));
    for ([_][]const u8{ "a\rb", "a\nb", "a\x00b", "\r\n" }) |v| try testing.expect(!http.header_safe(v));
}

/// A stream of the conversation `/chat/dm/1_1/plans` after its `after`
/// messages, held open, its head read. The conversation must hold them: a
/// stream after more than it holds is a 400.
const HeldStream = struct {
    connection: Io.net.Stream,
    reader: Io.net.Stream.Reader,
    buf: [16 * 1024]u8,

    fn open(s: *HeldStream, a: std.mem.Allocator, port: u16, comptime after: []const u8) !void {
        return s.open_with(a, port, after, "");
    }

    /// A stream opened with `more` headers, each ending CRLF.
    fn open_with(s: *HeldStream, a: std.mem.Allocator, port: u16, comptime after: []const u8, comptime more: []const u8) !void {
        const addr: Io.net.IpAddress = try .parse("127.0.0.1", port);
        s.connection = try addr.connect(io, .{ .mode = .stream });
        var w = s.connection.writer(io, &.{});
        try w.interface.writeAll(try ours(a, port, "GET /chat/dm/1_1/plans/stream?after=" ++ after ++ " HTTP/1.1", more ++ "\r\n"));
        s.reader = s.connection.reader(io, &s.buf);
        var last: [4]u8 = @splat(0);
        while (!std.mem.eql(u8, &last, "\r\n\r\n")) {
            std.mem.copyForwards(u8, last[0..3], last[1..4]);
            last[3] = try s.reader.interface.takeByte();
        }
    }

    /// The next line the stream sends, or null when the server ended it.
    fn line(s: *HeldStream) !?[]const u8 {
        return s.reader.interface.takeDelimiterInclusive('\n') catch |e| switch (e) {
            error.EndOfStream => null,
            else => e,
        };
    }
};

test "a holder at its cap ends its own oldest stream for a new one, and its newer ones still get every frame" {
    const r = try Running.start(.{ .streams_per_holder = 2 });
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    // A conversation's stream needs its transcript, so the first message
    // starts it.
    const started = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", "content-length: 10\r\n\r\nmarkdown=x"));
    try testing.expectEqual(303, try status(started));
    var streams: [3]HeldStream = undefined;
    for (&streams) |*s| try s.open(a, port, "1");
    defer for (&streams) |*s| s.connection.close(io);
    const posted = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", "content-length: 10\r\n\r\nmarkdown=y"));
    try testing.expectEqual(303, try status(posted));
    // The first was ended for the third, before the post: closed, no frame.
    try testing.expectEqual(null, try streams[0].line());
    for (streams[1..]) |*s| try testing.expectEqualStrings("id: 2\n", (try s.line()).?);
}

test "a holder at its 8 streams is given a ninth, its oldest ended in the same turn and the other seven left live" {
    const r = try Running.start(.{});
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    const started = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", "content-length: 10\r\n\r\nmarkdown=x"));
    try testing.expectEqual(303, try status(started));
    const parsed: http.Parsed = .{
        .method = "GET",
        .path = "/chat/dm/1_1/plans/stream",
        .query = "after=1",
        .headers = &.{
            .{ .name = "host", .value = try std.fmt.allocPrint(a, "127.0.0.1:{d}", .{port}) },
            .{ .name = "cookie", .value = steve_cookie["cookie: ".len .. steve_cookie.len - "\r\n".len] },
        },
        .body = "",
        .port = port,
    };
    // Each stream's own socket, which ending it shuts.
    var listener = try http.listen_alone(0);
    defer listener.deinit(io);
    const address: Io.net.IpAddress = .{ .ip4 = .loopback(listener.socket.address.getPort()) };
    var clients: [9]Io.net.Stream = undefined;
    var connections: [9]Io.net.Stream = undefined;
    for (&clients, &connections) |*client, *connection| {
        client.* = try address.connect(io, .{ .mode = .stream });
        connection.* = try listener.accept(io);
    }
    defer for (clients, connections) |client, connection| {
        client.close(io);
        connection.close(io);
    };
    // Nine turns, one after another, so no thread decides.
    var opened: [9]http.OpenStream = undefined;
    var taken: usize = 0;
    defer for (opened[0..taken]) |o| r.server.close_stream(o);
    for (&opened, connections) |*o, connection| {
        o.* = switch (r.server.answer_in_turn(a, connection, parsed)) {
            .stream => |st| st,
            .whole => return error.TestNotAStream,
        };
        taken += 1;
    }
    // The oldest was ended for the ninth: its subscriber ended, its socket
    // shut, and its slot the ninth's, so its own let-go gives back nothing.
    const ended = opened[0].sub.next(0);
    if (ended == .frame) gpa.free(ended.frame);
    try testing.expectEqual(.ended, std.meta.activeTag(ended));
    var buf: [16]u8 = undefined;
    var reader = clients[0].reader(io, &buf);
    try testing.expectError(error.EndOfStream, reader.interface.takeByte());
    try testing.expectEqual(opened[0].held.slot, opened[8].held.slot);
    try testing.expectEqual(8, r.server.slots.count(io));
    // The other eight, the ninth among them, are live.
    for (opened[1..]) |o| {
        const next = o.sub.next(0);
        if (next == .frame) gpa.free(next.frame);
        try testing.expectEqual(.idle, std.meta.activeTag(next));
    }
}

test "a stream whose turn ends just before its holder's streams are ended is ended with them, and gets no frame published after" {
    const r = try Running.start(.{});
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    const started = try exchange(a, port, try ours(a, port, "POST /chat/dm/1_1/plans HTTP/1.1", "content-length: 10\r\n\r\nmarkdown=x"));
    try testing.expectEqual(303, try status(started));
    const parsed: http.Parsed = .{
        .method = "GET",
        .path = "/chat/dm/1_1/plans/stream",
        .query = "after=1",
        .headers = &.{
            .{ .name = "host", .value = try std.fmt.allocPrint(a, "127.0.0.1:{d}", .{port}) },
            .{ .name = "cookie", .value = steve_cookie["cookie: ".len .. steve_cookie.len - "\r\n".len] },
        },
        .body = "",
        .port = port,
    };
    // The stream's own socket, which ending it shuts.
    var listener = try http.listen_alone(0);
    defer listener.deinit(io);
    const address: Io.net.IpAddress = .{ .ip4 = .loopback(listener.socket.address.getPort()) };
    const client = try address.connect(io, .{ .mode = .stream });
    defer client.close(io);
    const connection = try listener.accept(io);
    defer connection.close(io);
    // The three turns in the order that lost the stream: it opens, its
    // holder's streams are ended (as a revocation does), then a frame is
    // published on its key. Called one after another, so no thread decides.
    const opened = switch (r.server.answer_in_turn(a, connection, parsed)) {
        .stream => |st| st,
        .whole => return error.TestNotAStream,
    };
    defer r.server.close_stream(opened);
    {
        r.server.turn.lockUncancelable(io);
        defer r.server.turn.unlock(io);
        r.server.slots.end_holder(io, opened.answer.holder);
    }
    {
        r.server.turn.lockUncancelable(io);
        defer r.server.turn.unlock(io);
        r.server.hub.publish(opened.answer.keys[0], "id: 2\n\n");
    }
    const next = opened.sub.next(0);
    if (next == .frame) gpa.free(next.frame);
    try testing.expectEqual(.ended, std.meta.activeTag(next));
    // Its socket was shut too, so the browser sees it end.
    var buf: [16]u8 = undefined;
    var reader = client.reader(io, &buf);
    try testing.expectError(error.EndOfStream, reader.interface.takeByte());
}

/// An allocator that counts the bytes its child holds for it, so a test can
/// see how much a server keeps.
const Counting = struct {
    child: std.mem.Allocator,
    held: std.atomic.Value(usize) = .init(0),

    fn allocator(c: *Counting) std.mem.Allocator {
        return .{ .ptr = c, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }

    fn of(ctx: *anyopaque) *Counting {
        return @ptrCast(@alignCast(ctx));
    }

    fn moved(c: *Counting, from: usize, to: usize) void {
        if (to >= from) _ = c.held.fetchAdd(to - from, .monotonic) else _ = c.held.fetchSub(from - to, .monotonic);
    }

    fn alloc(ctx: *anyopaque, len: usize, alignment: std.mem.Alignment, ret: usize) ?[*]u8 {
        const p = of(ctx).child.rawAlloc(len, alignment, ret) orelse return null;
        of(ctx).moved(0, len);
        return p;
    }

    fn resize(ctx: *anyopaque, memory: []u8, alignment: std.mem.Alignment, new_len: usize, ret: usize) bool {
        if (!of(ctx).child.rawResize(memory, alignment, new_len, ret)) return false;
        of(ctx).moved(memory.len, new_len);
        return true;
    }

    fn remap(ctx: *anyopaque, memory: []u8, alignment: std.mem.Alignment, new_len: usize, ret: usize) ?[*]u8 {
        const p = of(ctx).child.rawRemap(memory, alignment, new_len, ret) orelse return null;
        of(ctx).moved(memory.len, new_len);
        return p;
    }

    fn free(ctx: *anyopaque, memory: []u8, alignment: std.mem.Alignment, ret: usize) void {
        of(ctx).child.rawFree(memory, alignment, ret);
        of(ctx).moved(memory.len, 0);
    }
};

/// An allocator that refuses every allocation while `refusing` is set, and
/// is its child's otherwise, so a test can run a server out of memory.
const Refusing = struct {
    child: std.mem.Allocator,
    refusing: std.atomic.Value(bool) = .init(false),

    fn allocator(r: *Refusing) std.mem.Allocator {
        return .{ .ptr = r, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }

    fn of(ctx: *anyopaque) *Refusing {
        return @ptrCast(@alignCast(ctx));
    }

    fn alloc(ctx: *anyopaque, len: usize, alignment: std.mem.Alignment, ret: usize) ?[*]u8 {
        if (of(ctx).refusing.load(.monotonic)) return null;
        return of(ctx).child.rawAlloc(len, alignment, ret);
    }

    fn resize(ctx: *anyopaque, memory: []u8, alignment: std.mem.Alignment, new_len: usize, ret: usize) bool {
        if (of(ctx).refusing.load(.monotonic) and new_len > memory.len) return false;
        return of(ctx).child.rawResize(memory, alignment, new_len, ret);
    }

    fn remap(ctx: *anyopaque, memory: []u8, alignment: std.mem.Alignment, new_len: usize, ret: usize) ?[*]u8 {
        if (of(ctx).refusing.load(.monotonic) and new_len > memory.len) return null;
        return of(ctx).child.rawRemap(memory, alignment, new_len, ret);
    }

    fn free(ctx: *anyopaque, memory: []u8, alignment: std.mem.Alignment, ret: usize) void {
        of(ctx).child.rawFree(memory, alignment, ret);
    }
};

test "the host's own 500, for a request it has no memory to read, says nosniff; with memory again, the page" {
    var refusing: Refusing = .{ .child = gpa };
    const r = try Running.start_on(.{}, refusing.allocator());
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    refusing.refusing.store(true, .monotonic);
    const starved = try exchange(a, port, try ours(a, port, page_of, "\r\n"));
    refusing.refusing.store(false, .monotonic);
    try testing.expectEqual(500, try host_status(starved));
    try testing.expect(has(starved, "failed\n"));
    try testing.expectEqual(200, try status(try exchange(a, port, try ours(a, port, page_of, "\r\n"))));
}

test "a held stream keeps none of its call's arena: the transcript read, decoded and rendered is freed once its backlog is sent" {
    var counting: Counting = .{ .child = gpa };
    const r = try Running.start_on(.{}, counting.allocator());
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    // A transcript of 100 messages of 4,000 bytes each.
    const messages = 100;
    var transcript: std.ArrayList(u8) = .empty;
    for (1..messages + 1) |n| try transcript.print(a, "-------------\nMSG_plans_{d}\nfrom: Steve\ndate: 2026-11-02T18:02:11Z\n\n{s}\n\n", .{ n, @as([4000]u8, @splat('x')) });
    try r.data.dir.createDirPath(io, "chat/dm/1_1/plans");
    try r.data.dir.writeFile(io, .{ .sub_path = "chat/dm/1_1/plans/transcript", .data = transcript.items });
    var stream: HeldStream = undefined;
    try stream.open(a, port, "0");
    defer stream.connection.close(io);
    // The backlog whole: every message's frame.
    var frames: usize = 0;
    while (frames < messages) {
        const line = (try stream.line()) orelse return error.TestStreamEnded;
        if (std.mem.startsWith(u8, line, "id: ")) frames += 1;
    }
    // What the server holds while the stream stays open: a few small
    // records, none of the transcript.
    for (0..200) |_| {
        if (counting.held.load(.monotonic) < 64 * 1024) break;
        try Io.Clock.Duration.sleep(.{ .clock = .awake, .raw = .fromMilliseconds(10) }, io);
    }
    try testing.expect(counting.held.load(.monotonic) < 64 * 1024);
    try testing.expect(transcript.items.len > 400_000);
}

test "the app's start: an empty data folder gets the first chat; one holding part of a chat, or a broken one, is refused, and the server doesn't listen" {
    var empty = testing.tmpDir(.{});
    defer empty.cleanup();
    const empty_root: files.DataRoot = .{ .io = io, .dir = empty.dir };
    var start_watch: folder_watch.FolderWatch = .{};
    defer start_watch.deinit();
    try http.start_app(io, gpa, &empty_root, &start_watch);
    var buf: [64]u8 = undefined;
    try testing.expectEqualStrings("2\n", try empty.dir.readFile(io, "auth/next-id.txt", &buf));
    // Started again, it reads the chat it made.
    try http.start_app(io, gpa, &empty_root, &start_watch);

    // An account and no counter of ids: part of a chat.
    var partial = testing.tmpDir(.{});
    defer partial.cleanup();
    try partial.dir.createDirPath(io, "auth/1");
    try partial.dir.writeFile(io, .{ .sub_path = "auth/1/name", .data = "Steve" });
    const partial_root: files.DataRoot = .{ .io = io, .dir = partial.dir };
    try testing.expectError(error.AppStartFailed, http.start_app(io, gpa, &partial_root, &start_watch));
    try testing.expectError(error.AppStartFailed, http.Server.listen(io, gpa, .{ .port = 0, .root = &partial_root }));

    // A counter behind its users: no chat.
    try partial.dir.writeFile(io, .{ .sub_path = "auth/next-id.txt", .data = "1\n" });
    try testing.expectError(error.AppStartFailed, http.start_app(io, gpa, &partial_root, &start_watch));
    // Mended, it starts.
    try partial.dir.writeFile(io, .{ .sub_path = "auth/next-id.txt", .data = "2\n" });
    try http.start_app(io, gpa, &partial_root, &start_watch);

    // An account cut short as it was made, its owner written and no name:
    // no account, and the chat still starts. Its name written, it is one.
    try partial.dir.createDirPath(io, "auth/2");
    try partial.dir.writeFile(io, .{ .sub_path = "auth/2/owner", .data = "1" });
    try partial.dir.writeFile(io, .{ .sub_path = "auth/next-id.txt", .data = "3\n" });
    try http.start_app(io, gpa, &partial_root, &start_watch);
    try partial.dir.writeFile(io, .{ .sub_path = "auth/2/name", .data = "CC" });
    try http.start_app(io, gpa, &partial_root, &start_watch);
    // A name that is no name still stops the start: only a missing one is
    // an account cut short.
    try partial.dir.writeFile(io, .{ .sub_path = "auth/2/name", .data = "C!C" });
    try testing.expectError(error.AppStartFailed, http.start_app(io, gpa, &partial_root, &start_watch));
}

/// A sign-in by no one, the form `form`, on a connection of its own, with
/// memory of its own, so several can run at once: its status.
fn sign_in_by_form(port: u16, form: []const u8) !u16 {
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const bytes = try exchange(a, port, try std.fmt.allocPrint(a, "POST /login HTTP/1.1\r\nhost: 127.0.0.1:{d}\r\ncontent-type: application/x-www-form-urlencoded\r\ncontent-length: {d}\r\n\r\n{s}", .{ port, form.len, form }));
    return try status(bytes);
}

/// A sign-in with `form`, one at a time, answered `want` after running
/// bcrypt exactly once, so its time is a check's whichever way it went;
/// `path` names the way in a failure.
fn expect_one_bcrypt_run(r: *Running, path: []const u8, form: []const u8, want: u16) !void {
    const compared = &r.server.password_checks.compared;
    const before = compared.load(.monotonic);
    const got = try sign_in_by_form(r.server.port(), form);
    const runs = compared.load(.monotonic) - before;
    if (got == want and runs == 1) return;
    std.debug.print("a sign-in by {s}: answered {d} after {d} bcrypt runs, not {d} after 1\n", .{ path, got, runs, want });
    return error.TestUnexpectedResult;
}

const SignInAnswer = @typeInfo(@TypeOf(sign_in_by_form)).@"fn".return_type.?;

/// Steve's password file holding a bcrypt hash, at the cost the server
/// writes one, of `password`.
fn set_steve_password(r: *Running, password: []const u8) !void {
    var buf: [sign_in.bcrypt_hash_length]u8 = undefined;
    try r.data.dir.writeFile(io, .{ .sub_path = "auth/1/password", .data = sign_in.bcrypt_hash_of_password(io, password, &buf) });
}

test "the checks' bucket: a burst at once is checked, the one past it a 429 with no check run, and any after it too until the bucket refills" {
    const r = try Running.start(.{ .password_check_burst = 5, .password_check_refill_ms = 600_000 });
    defer r.stop();
    const port = r.server.port();
    try set_steve_password(r, "right");
    var burst: [6]Io.Future(SignInAnswer) = undefined;
    for (&burst) |*f| f.* = try io.concurrent(sign_in_by_form, .{ port, "name=Nobody&password=guess" });
    var checked: usize = 0;
    var refused: usize = 0;
    for (&burst) |*f| {
        const answer = try f.await(io);
        if (answer == 401) checked += 1;
        if (answer == 429) refused += 1;
    }
    try testing.expectEqual(5, checked);
    try testing.expectEqual(1, refused);
    try testing.expectEqual(5, r.server.password_checks.spent.load(.monotonic));
    // The right password for a human: still a 429, nothing checked.
    try testing.expectEqual(429, try sign_in_by_form(port, "name=Steve&password=right"));
    try testing.expectEqual(5, r.server.password_checks.spent.load(.monotonic));
}

test "a sign-in runs bcrypt once on every path a name can take, so its time never tells a stranger which names exist; a stored hash that is no hash answers as a wrong password" {
    const r = try Running.start(.{ .password_check_burst = 20 });
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    const made = try exchange(a, port, try ours(a, port, "POST /agents HTTP/1.1", "content-type: application/x-www-form-urlencoded\r\ncontent-length: 7\r\n\r\nname=CC"));
    try testing.expectEqual(303, try status(made));
    const spent = &r.server.password_checks.spent;
    // Running's own password file holds no hash: the host refuses it
    // unread, a check spent, then the dummy hash is compared.
    try expect_one_bcrypt_run(r, "a human whose password file holds no hash", "name=Steve&password=guess", 401);
    try testing.expectEqual(2, spent.load(.monotonic));
    try set_steve_password(r, "right");
    try expect_one_bcrypt_run(r, "a human with a wrong password", "name=Steve&password=guess", 401);
    try expect_one_bcrypt_run(r, "a human with the right password", "name=Steve&password=right", 303);
    try expect_one_bcrypt_run(r, "a name no one has", "name=Nobody&password=guess", 401);
    try expect_one_bcrypt_run(r, "an agent's name", "name=CC&password=guess", 401);
    try r.data.dir.deleteFile(io, "auth/1/password");
    try expect_one_bcrypt_run(r, "a human with no password file", "name=Steve&password=guess", 401);
    try testing.expectEqual(7, spent.load(.monotonic));
    // A form that names no one at all is refused by its spelling, unchecked.
    try testing.expectEqual(401, try sign_in_by_form(port, "name=No%20one!&password=guess"));
    try testing.expectEqual(401, try sign_in_by_form(port, "name=Nobody&password="));
    try testing.expectEqual(7, spent.load(.monotonic));
    try testing.expectEqual(6, r.server.password_checks.compared.load(.monotonic));
}

test "a password's check lets the turn go: a page is answered while bcrypt runs" {
    const r = try Running.start(.{});
    defer r.stop();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const port = r.server.port();
    try set_steve_password(r, "right");
    const began = Io.Clock.now(.awake, io);
    var check = try io.concurrent(sign_in_by_form, .{ port, "name=Steve&password=guess" });
    const head_start_ms = 50;
    try Io.Clock.Duration.sleep(.{ .clock = .awake, .raw = .fromMilliseconds(head_start_ms) }, io);
    const page_began = Io.Clock.now(.awake, io);
    const page = try exchange(a, port, try std.fmt.allocPrint(a, "GET /login HTTP/1.1\r\nhost: 127.0.0.1:{d}\r\n\r\n", .{port}));
    const page_ms = page_began.untilNow(io, .awake).toMilliseconds();
    const checked = try check.await(io);
    const check_ms = began.untilNow(io, .awake).toMilliseconds();
    try testing.expectEqual(200, try status(page));
    try testing.expectEqual(401, checked);
    // bcrypt took long enough to matter, and the page took a fraction of it.
    try testing.expect(check_ms >= head_start_ms + 30);
    try testing.expect(page_ms * 2 < check_ms - head_start_ms);
}

test "a port another server listens on is refused, never shared" {
    var first = try http.listen_alone(0);
    defer first.deinit(io);
    const port = first.socket.address.getPort();
    try testing.expectError(error.PortTaken, http.listen_alone(port));
    // Nor does std's `.reuse_address`, SO_REUSEPORT and all, share it.
    const address: Io.net.IpAddress = .{ .ip4 = .loopback(port) };
    try testing.expectError(error.AddressInUse, address.listen(io, .{ .reuse_address = true }));
    // A whole server is refused it too, before its app starts: its data
    // root, empty, is neither read nor seeded.
    var other = testing.tmpDir(.{ .iterate = true });
    defer other.cleanup();
    const other_root: files.DataRoot = .{ .io = io, .dir = other.dir };
    try testing.expectError(error.PortTaken, http.Server.listen(io, gpa, .{ .port = port, .root = &other_root }));
    var names = other.dir.iterate();
    try testing.expectEqual(null, try names.next(io));
}

test "a restart binds its port at once, past the last run's connections in TIME_WAIT" {
    var first = try http.listen_alone(0);
    const port = first.socket.address.getPort();
    const address: Io.net.IpAddress = .{ .ip4 = .loopback(port) };
    const client = try address.connect(io, .{ .mode = .stream });
    // The server closes first, as `connection: close` has it, so its side
    // of the connection waits in TIME_WAIT on the port.
    const served = try first.accept(io);
    served.close(io);
    var buf: [16]u8 = undefined;
    var r = client.reader(io, &buf);
    try testing.expectError(error.EndOfStream, r.interface.takeByte());
    client.close(io);
    first.deinit(io);
    var again = try http.listen_alone(port);
    again.deinit(io);
}
