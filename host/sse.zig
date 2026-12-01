//! Server-sent events: a stream's headers, its keepalive, and the cap on
//! the streams held at once. host/http.zig writes a stream: the head and
//! the app's first bytes, then each frame published to its key, as it is.
//! The body ends when the connection does, never chunked.

const std = @import("std");
const Io = std.Io;
const net = Io.net;
const bus = @import("bus.zig");

/// The host's stream headers, written before the app's: the type, never
/// cached, and never buffered by a proxy, so frames arrive live.
pub const headers = [_]std.http.Header{
    .{ .name = "content-type", .value = "text/event-stream" },
    .{ .name = "cache-control", .value = "no-cache" },
    .{ .name = "x-accel-buffering", .value = "no" },
};

/// The keepalive, a comment line, which a browser ignores. A stream quiet
/// this long sends it, and a reader that has gone is noticed when the
/// write fails.
pub const ping = ": ping\n\n";

/// The most bytes a holder's name may be.
pub const holder_most = 64;

/// The most keys one stream is held open on: a conversation's, say, and
/// its viewer's own.
pub const keys_most = 4;

/// The streams held at once, and by whom. A stream takes a slot named for
/// its holder, the bytes the app gives. A holder at its own cap has its own
/// oldest stream ended for the new one, never another's, so one user opening
/// streams ends only their own. A stream whose reader has gone, and which
/// no failed write has ended yet, is older than the page now opening, so it
/// is the one to go, and dead streams never keep a holder out.
///
/// This loops only when one holder has more live pages than its cap: each
/// ended page's browser reconnects and ends the next oldest of that same
/// holder, and no other holder's stream. A user reads from one device at a
/// time, and the cap is 8 (`Limits.streams_per_holder`), so that is a user
/// with nine pages open, whose own pages churn. The loop issue #2 found
/// came from the same eviction; refusing the ninth with a 429 stopped it,
/// but left a holder whose slots dead streams filled with no stream at all.
///
/// When every slot is held, the oldest stream of the holder holding the
/// most is ended. An ended stream's socket is shut and its subscriber
/// ended, so its task stops waiting at once and lets the slot go.
pub const Slots = struct {
    mutex: Io.Mutex = .init,
    held: [most_ever]?Slot = @splat(null),
    tickets: u64 = 0,

    /// The most slots a server may have; its limits may say fewer.
    pub const most_ever = 64;

    const Slot = struct {
        stream: net.Stream,
        sub: *bus.Subscriber,
        ticket: u64,
        holder: [holder_most]u8,
        holder_len: usize,

        fn held_by(x: *const Slot, holder: []const u8) bool {
            return std.mem.eql(u8, x.holder[0..x.holder_len], holder);
        }
    };

    pub const Held = struct { slot: usize, ticket: u64 };

    /// A stream wanting a slot: its holder, its socket, and its subscriber,
    /// which lives until its task lets the slot go.
    pub const Holding = struct { holder: []const u8, stream: net.Stream, sub: *bus.Subscriber };

    /// The slots in use, of `most_ever`, and the most one holder may hold.
    pub const Most = struct { all: u32, per_holder: u32 };

    /// How `hold` gave a stream its slot: a free one, or one whose stream
    /// it ended for it, named by `ended`. A stream is always given one.
    pub const Taken = union(enum) {
        /// A free slot.
        admitted: Held,
        /// Its holder held `Most.per_holder`: its own oldest ended.
        admitted_evicting_own: Evicting,
        /// Every slot was held: the busiest holder's oldest ended.
        admitted_evicting_busiest: Evicting,

        pub const Evicting = struct { held: Held, ended: Held };

        /// The new stream's slot, whichever way it came.
        pub fn slot(t: Taken) Held {
            return switch (t) {
                .admitted => |h| h,
                .admitted_evicting_own, .admitted_evicting_busiest => |e| e.held,
            };
        }
    };

    /// A slot for `wanting.stream`, held by `wanting.holder`: that holder's
    /// oldest ended for it when it holds `most.per_holder`; else a free one;
    /// else the oldest of the holder holding the most, ended.
    pub fn hold(s: *Slots, io: Io, most: Most, wanting: Holding) Taken {
        const holder = wanting.holder;
        std.debug.assert(holder.len <= holder_most);
        s.mutex.lockUncancelable(io);
        defer s.mutex.unlock(io);
        const n = @min(most.all, most_ever);
        s.tickets += 1;
        var free: ?usize = null;
        var own: usize = 0;
        var own_oldest: ?usize = null;
        for (s.held[0..n], 0..) |*h, i| {
            if (h.*) |*x| {
                if (x.held_by(holder)) {
                    own += 1;
                    if (own_oldest == null or x.ticket < s.held[own_oldest.?].?.ticket) own_oldest = i;
                }
            } else if (free == null) free = i;
        }
        if (own >= @max(most.per_holder, 1)) {
            const ended = s.end(io, own_oldest.?);
            return .{ .admitted_evicting_own = .{ .held = s.put(ended.slot, wanting), .ended = ended } };
        }
        if (free) |i| return .{ .admitted = s.put(i, wanting) };
        const ended = s.end(io, s.busiest_oldest(n));
        return .{ .admitted_evicting_busiest = .{ .held = s.put(ended.slot, wanting), .ended = ended } };
    }

    /// Slot `i` given to `wanting`, under this hold's ticket.
    fn put(s: *Slots, i: usize, wanting: Holding) Held {
        const holder = wanting.holder;
        var slot: Slot = .{ .stream = wanting.stream, .sub = wanting.sub, .ticket = s.tickets, .holder = undefined, .holder_len = holder.len };
        @memcpy(slot.holder[0..holder.len], holder);
        s.held[i] = slot;
        return .{ .slot = i, .ticket = s.tickets };
    }

    /// Slot `i`'s stream ended, its socket shut and its subscriber ended:
    /// the slot as that stream held it.
    fn end(s: *Slots, io: Io, i: usize) Held {
        const x = s.held[i].?;
        x.sub.end();
        x.stream.shutdown(io, .both) catch {};
        return .{ .slot = i, .ticket = x.ticket };
    }

    /// Of the first `n` slots, all held: the oldest stream of the holder
    /// holding the most, the oldest of all among holders tied.
    fn busiest_oldest(s: *const Slots, n: usize) usize {
        var best: usize = 0;
        var best_count: usize = 0;
        for (s.held[0..n], 0..) |h, i| {
            const x = h.?;
            var c: usize = 0;
            var oldest = i;
            for (s.held[0..n], 0..) |o, j| {
                if (o.?.held_by(x.holder[0..x.holder_len])) {
                    c += 1;
                    if (o.?.ticket < s.held[oldest].?.ticket) oldest = j;
                }
            }
            if (c > best_count or (c == best_count and s.held[oldest].?.ticket < s.held[best].?.ticket)) {
                best = oldest;
                best_count = c;
            }
        }
        return best;
    }

    /// Every stream `holder` holds ended now, each socket shut and each
    /// subscriber ended, so each task stops at once and lets its slot go.
    /// The app asks this when what admitted the holder stops admitting it,
    /// such as an agent's key revoked.
    pub fn end_holder(s: *Slots, io: Io, holder: []const u8) void {
        s.mutex.lockUncancelable(io);
        defer s.mutex.unlock(io);
        for (s.held, 0..) |h, i| if (h) |x| if (x.held_by(holder)) {
            _ = s.end(io, i);
        };
    }

    /// `h`'s slot given back, unless a newer stream has taken it.
    pub fn let_go(s: *Slots, io: Io, h: Held) void {
        s.mutex.lockUncancelable(io);
        defer s.mutex.unlock(io);
        if (s.held[h.slot]) |x| if (x.ticket == h.ticket) {
            s.held[h.slot] = null;
        };
    }

    pub fn count(s: *Slots, io: Io) usize {
        s.mutex.lockUncancelable(io);
        defer s.mutex.unlock(io);
        var n: usize = 0;
        for (s.held) |h| if (h != null) {
            n += 1;
        };
        return n;
    }
};
