// SPDX-License-Identifier: LGPL-2.1-or-later WITH Simple-Library-Usage-exception
//! Lenstra's elliptic-curve factoring method (ECM) for odd numbers without
//! small factors, used by factor.zig after Pollard rho has given up.
//!
//! Written from the published mathematics, not from any other implementation:
//!
//! - H. W. Lenstra Jr., "Factoring integers with elliptic curves", Annals of
//!   Mathematics 126 (1987) 649-673: the method.
//! - P. L. Montgomery, "Speeding the Pollard and elliptic curve methods of
//!   factorization", Math. Comp. 48 (1987) 243-264: x-only curve arithmetic
//!   (differential addition and doubling, the ladder) and the standard
//!   continuation (stage 2) with a baby-step giant-step walk over the primes.
//! - H. Suyama, "Informatique et factorisation", 1985 (as described in
//!   Zimmermann and Dodson, "20 years of ECM", ANTS-VII, 2006): curves of
//!   known group order divisible by 12, from one integer parameter sigma.
//! - C. K. Koc, T. Acar, B. S. Kaliski Jr., "Analyzing and comparing
//!   Montgomery multiplication algorithms", IEEE Micro 16 (1996): the CIOS
//!   word-by-word Montgomery product.
//!
//! The modulus is held in a fixed number of 64-bit limbs (a comptime
//! parameter), so memory is bounded by the size of the input: the baby-step
//! table has at most 240 points.

const std = @import("std");
const big = std.math.big.int;
const Managed = big.Managed;
const Allocator = std.mem.Allocator;

pub const Error = Allocator.Error || error{TooHard};

/// Largest modulus handled, in limbs (2048 bits).
pub const max_limbs = 32;

/// One round of the search: stage 1 bound and the number of curves tried.
const Level = struct { b1: u32, curves: u32 };

/// Escalating effort (bounds and curve counts follow the usual guidance for
/// finding factors of 15, 20, ... 35 digits; Zimmermann and Dodson 2006,
/// scaled up because stage 2 here is a plain continuation with B2 = 50 B1).
const levels = [_]Level{
    .{ .b1 = 1000, .curves = 20 },
    .{ .b1 = 2000, .curves = 30 },
    .{ .b1 = 5000, .curves = 50 },
    .{ .b1 = 11000, .curves = 110 },
    .{ .b1 = 25000, .curves = 200 },
    .{ .b1 = 50000, .curves = 330 },
    .{ .b1 = 120000, .curves = 500 },
    .{ .b1 = 250000, .curves = 700 },
    .{ .b1 = 1000000, .curves = 1500 },
};

/// Total number of curves a full search tries before giving up.
pub fn totalCurves() u64 {
    var t: u64 = 0;
    for (levels) |l| t += l.curves;
    return t;
}

/// Find a nontrivial factor of the odd composite `n` (no prime factor
/// below 7 is required, but 2 and 3 must not divide n). Returns null when
/// the search is exhausted or n has more than `max_limbs` limbs.
pub fn find(gpa: Allocator, n: *const Managed) Error!?Managed {
    const bits = n.bitCountAbs();
    // ECM cannot split a prime power p^k when p is large; take the root.
    if (try perfectPowerRoot(gpa, n)) |root| return root;
    if (bits > 64 * max_limbs) return null;
    const need = (bits + 63) / 64;
    inline for ([_]usize{ 2, 4, 8, 16, 32 }) |l| {
        if (need <= l) return search(l, gpa, n);
    }
    return null;
}

fn Ring(comptime L: usize) type {
    return struct {
        const Self = @This();
        const E = [L]u64;

        n: E,
        ninv: u64, // -n^-1 mod 2^64
        r2: E, // R^2 mod n, R = 2^(64 L)
        one: E, // R mod n (1 in Montgomery form)

        fn init(gpa: Allocator, nb: *const Managed) Allocator.Error!Self {
            var s: Self = undefined;
            s.n = fromBig(nb);
            var inv: u64 = s.n[0]; // correct to 3 bits
            for (0..5) |_| inv *%= 2 -% s.n[0] *% inv;
            s.ninv = 0 -% inv;
            var t = try Managed.initSet(gpa, 1);
            defer t.deinit();
            try t.shiftLeft(&t, 64 * L);
            var q = try Managed.init(gpa);
            defer q.deinit();
            var r = try Managed.init(gpa);
            defer r.deinit();
            try Managed.divFloor(&q, &r, &t, nb);
            s.one = fromBig(&r);
            var r2t = try Managed.init(gpa);
            defer r2t.deinit();
            try r2t.mul(&r, &r);
            try Managed.divFloor(&q, &r, &r2t, nb);
            s.r2 = fromBig(&r);
            return s;
        }

        fn fromBig(x: *const Managed) E {
            var e: E = @splat(0);
            const limbs = x.toConst().limbs;
            const k = @min(limbs.len, L);
            @memcpy(e[0..k], limbs[0..k]);
            return e;
        }

        fn toBig(gpa: Allocator, e: E) Allocator.Error!Managed {
            var m = try Managed.init(gpa);
            errdefer m.deinit();
            try m.ensureCapacity(L);
            @memcpy(m.limbs[0..L], &e);
            m.setMetadata(true, L);
            m.normalize(L);
            return m;
        }

        fn geq(a: E, b: E) bool {
            var i: usize = L;
            while (i > 0) {
                i -= 1;
                if (a[i] != b[i]) return a[i] > b[i];
            }
            return true;
        }

        fn subRaw(a: E, b: E) struct { E, u1 } {
            var r: E = undefined;
            var borrow: u1 = 0;
            for (0..L) |i| {
                const d1 = @subWithOverflow(a[i], b[i]);
                const d2 = @subWithOverflow(d1[0], borrow);
                r[i] = d2[0];
                borrow = d1[1] | d2[1];
            }
            return .{ r, borrow };
        }

        fn add(s: *const Self, a: E, b: E) E {
            var r: E = undefined;
            var carry: u1 = 0;
            for (0..L) |i| {
                const d1 = @addWithOverflow(a[i], b[i]);
                const d2 = @addWithOverflow(d1[0], carry);
                r[i] = d2[0];
                carry = d1[1] | d2[1];
            }
            if (carry == 1 or geq(r, s.n)) return subRaw(r, s.n)[0];
            return r;
        }

        fn sub(s: *const Self, a: E, b: E) E {
            const d = subRaw(a, b);
            if (d[1] == 1) {
                var r: E = undefined;
                var carry: u1 = 0;
                for (0..L) |i| {
                    const d1 = @addWithOverflow(d[0][i], s.n[i]);
                    const d2 = @addWithOverflow(d1[0], carry);
                    r[i] = d2[0];
                    carry = d1[1] | d2[1];
                }
                return r;
            }
            return d[0];
        }

        /// a * b * R^-1 mod n for a, b < n (CIOS).
        fn mul(s: *const Self, a: E, b: E) E {
            var t: [L + 2]u64 = @splat(0);
            for (0..L) |i| {
                var c: u64 = 0;
                for (0..L) |j| {
                    const v = @as(u128, t[j]) + @as(u128, a[j]) * b[i] + c;
                    t[j] = @truncate(v);
                    c = @truncate(v >> 64);
                }
                const v1 = @as(u128, t[L]) + c;
                t[L] = @truncate(v1);
                t[L + 1] = @truncate(v1 >> 64);
                const m = t[0] *% s.ninv;
                var v = @as(u128, t[0]) + @as(u128, m) * s.n[0];
                c = @truncate(v >> 64);
                for (1..L) |j| {
                    v = @as(u128, t[j]) + @as(u128, m) * s.n[j] + c;
                    t[j - 1] = @truncate(v);
                    c = @truncate(v >> 64);
                }
                const v2 = @as(u128, t[L]) + c;
                t[L - 1] = @truncate(v2);
                t[L] = t[L + 1] + @as(u64, @truncate(v2 >> 64));
            }
            var r: E = undefined;
            @memcpy(&r, t[0..L]);
            if (t[L] != 0 or geq(r, s.n)) return subRaw(r, s.n)[0];
            return r;
        }

        fn toMont(s: *const Self, a: E) E {
            return s.mul(a, s.r2);
        }

        fn fromMont(s: *const Self, a: E) E {
            var one_e: E = @splat(0);
            one_e[0] = 1;
            return s.mul(a, one_e);
        }

        fn small(s: *const Self, v: u64) E {
            var e: E = @splat(0);
            e[0] = v;
            return s.toMont(e);
        }

        fn isZero(a: E) bool {
            for (a) |w| if (w != 0) return false;
            return true;
        }
    };
}

/// A point of a Montgomery curve in x-only projective form (X : Z).
fn Point(comptime L: usize) type {
    return struct { x: [L]u64, z: [L]u64 };
}

/// Differential addition: P + Q given D = P - Q.
fn xadd(comptime L: usize, r: *const Ring(L), p: Point(L), q: Point(L), d: Point(L)) Point(L) {
    const u = r.mul(r.sub(p.x, p.z), r.add(q.x, q.z));
    const v = r.mul(r.add(p.x, p.z), r.sub(q.x, q.z));
    const s = r.add(u, v);
    const t = r.sub(u, v);
    return .{ .x = r.mul(d.z, r.mul(s, s)), .z = r.mul(d.x, r.mul(t, t)) };
}

/// Doubling on the curve with a24 = (A + 2) / 4.
fn xdbl(comptime L: usize, r: *const Ring(L), p: Point(L), a24: [L]u64) Point(L) {
    const s = r.add(p.x, p.z);
    const d = r.sub(p.x, p.z);
    const s2 = r.mul(s, s);
    const d2 = r.mul(d, d);
    const e = r.sub(s2, d2);
    return .{ .x = r.mul(s2, d2), .z = r.mul(e, r.add(d2, r.mul(a24, e))) };
}

/// k * P by the Montgomery ladder (k >= 1).
fn ladder(comptime L: usize, r: *const Ring(L), p: Point(L), k: u64, a24: [L]u64) Point(L) {
    if (k == 1) return p;
    var r0 = p;
    var r1 = xdbl(L, r, p, a24);
    var i: i32 = 62 - @as(i32, @intCast(@clz(k)));
    while (i >= 0) : (i -= 1) {
        if ((k >> @intCast(i)) & 1 == 1) {
            r0 = xadd(L, r, r0, r1, p);
            r1 = xdbl(L, r, r1, a24);
        } else {
            r1 = xadd(L, r, r0, r1, p);
            r0 = xdbl(L, r, r0, a24);
        }
    }
    return r0;
}

/// gcd(a, n) as a Managed (a may be zero, giving n).
fn gcdWith(comptime L: usize, gpa: Allocator, a: [L]u64, nb: *const Managed) Allocator.Error!Managed {
    var am = try Ring(L).toBig(gpa, a);
    defer am.deinit();
    var g = try Managed.init(gpa);
    errdefer g.deinit();
    try g.gcd(&am, nb);
    return g;
}

fn isNontrivial(g: *const Managed, nb: *const Managed) bool {
    return g.toConst().orderAgainstScalar(1) == .gt and g.toConst().order(nb.toConst()) == .lt;
}

/// Primes up to and including `limit`, ascending.
fn primesUpTo(gpa: Allocator, limit: u32) Allocator.Error![]u32 {
    const sieve = try gpa.alloc(bool, limit + 1);
    defer gpa.free(sieve);
    @memset(sieve, true);
    var list: std.ArrayList(u32) = .empty;
    errdefer list.deinit(gpa);
    var i: u32 = 2;
    while (i <= limit) : (i += 1) {
        if (!sieve[i]) continue;
        try list.append(gpa, i);
        var j: u64 = @as(u64, i) * i;
        while (j <= limit) : (j += i) sieve[@intCast(j)] = false;
    }
    return list.toOwnedSlice(gpa);
}

const stage2_d: u32 = 2310; // 2*3*5*7*11
const b2_factor: u64 = 50;

fn search(comptime L: usize, gpa: Allocator, nb: *const Managed) Error!?Managed {
    const R = Ring(L);
    const P = Point(L);
    const r = try R.init(gpa, nb);

    // Primes for stage 1 and the sieve of stage 2 never exceed these bounds.
    const top = levels[levels.len - 1].b1;
    const primes = try primesUpTo(gpa, top);
    defer gpa.free(primes);
    const b2_max: u64 = @as(u64, top) * b2_factor;
    var root: u32 = 1;
    while (@as(u64, root) * root < b2_max + stage2_d) root += 1;
    const base = primes[0..std.sort.upperBound(u32, primes, root, order32)];

    // Baby steps: odd j < D/2 coprime to D.
    var js: [stage2_d / 2]u32 = undefined;
    var nj: usize = 0;
    {
        var j: u32 = 1;
        while (j < stage2_d / 2) : (j += 2) {
            if (std.math.gcd(j, stage2_d) == 1) {
                js[nj] = j;
                nj += 1;
            }
        }
    }
    const baby = try gpa.alloc(P, nj);
    defer gpa.free(baby);
    const flags = try gpa.alloc(bool, stage2_d + 1);
    defer gpa.free(flags);

    var sigma: u64 = 6;
    for (levels) |lv| {
        for (0..lv.curves) |_| {
            defer sigma += 1;

            // Suyama's parametrisation: u = s^2 - 5, v = 4 s, x = u^3,
            // z = v^3, a24 = (v-u)^3 (3u+v) / (16 u^3 v).
            const u = r.small(sigma * sigma - 5);
            const v = r.small(4 * sigma);
            const uc = r.mul(r.mul(u, u), u);
            const vc = r.mul(r.mul(v, v), v);
            const vu = r.sub(v, u);
            const num = r.mul(r.mul(r.mul(vu, vu), vu), r.add(r.add(u, r.add(u, u)), v));
            const den = r.mul(r.small(16), r.mul(uc, v));
            const denp = r.fromMont(den);
            var inv = (try invert(L, gpa, denp, nb)) orelse {
                // Not invertible: the gcd is a factor (or the curve is bad).
                const g = try gcdWith(L, gpa, denp, nb);
                if (isNontrivial(&g, nb)) return g;
                var gg = g;
                gg.deinit();
                continue;
            };
            defer inv.deinit();
            const a24 = r.mul(num, r.toMont(R.fromBig(&inv)));
            const start = P{ .x = uc, .z = vc };

            // Stage 1: multiply by every prime power up to B1.
            var q = start;
            for (primes) |p| {
                if (p > lv.b1) break;
                var pe: u64 = p;
                while (pe * p <= lv.b1) pe *= p;
                q = ladder(L, &r, q, pe, a24);
            }
            {
                const g = try gcdWith(L, gpa, q.z, nb);
                if (isNontrivial(&g, nb)) return g;
                var gg = g;
                gg.deinit();
                if (R.isZero(q.z)) continue;
            }

            // Stage 2: look for a prime p in (B1, B2] with p Q = identity
            // modulo the unknown factor, by writing p = m D +- j and testing
            // x(mDQ) z(jQ) - x(jQ) z(mDQ) (Montgomery 1987, section 4).
            const b2: u64 = @as(u64, lv.b1) * b2_factor;
            {
                var s1 = q;
                const s2 = xdbl(L, &r, q, a24);
                var idx: usize = 0;
                var j: u32 = 1;
                // s1 = jQ, s2 = 2Q; prev = (j-2)Q for the differences.
                var prev = q;
                while (j < stage2_d / 2) : (j += 2) {
                    if (j == 1) {
                        // jQ = Q
                    } else if (j == 3) {
                        const t = xadd(L, &r, s2, s1, s1);
                        prev = s1;
                        s1 = t;
                    } else {
                        const t = xadd(L, &r, s1, s2, prev);
                        prev = s1;
                        s1 = t;
                    }
                    if (idx < nj and js[idx] == j) {
                        baby[idx] = s1;
                        idx += 1;
                    }
                }
            }
            const dq = ladder(L, &r, q, stage2_d, a24);
            var m: u64 = @max(2, lv.b1 / stage2_d);
            var mprev = ladder(L, &r, q, (m - 1) * stage2_d, a24);
            var mcur = ladder(L, &r, q, m * stage2_d, a24);
            var acc = r.one;
            while (m * stage2_d <= b2 + stage2_d / 2) : (m += 1) {
                // Flags for the numbers m D - D/2 .. m D + D/2.
                const lo: u64 = m * stage2_d - stage2_d / 2;
                @memset(flags, true);
                for (base) |p| {
                    var s: u64 = (lo + p - 1) / p * p;
                    if (s < @as(u64, p) * p) s = @as(u64, p) * p;
                    while (s <= lo + stage2_d) : (s += p) flags[@intCast(s - lo)] = false;
                }
                for (js[0..nj], baby[0..nj]) |j, bp| {
                    const hi = m * stage2_d + j;
                    const lw = m * stage2_d - j;
                    if (flags[@intCast(hi - lo)] or flags[@intCast(lw - lo)]) {
                        const d = r.sub(r.mul(mcur.x, bp.z), r.mul(bp.x, mcur.z));
                        acc = r.mul(acc, d);
                    }
                }
                const next = xadd(L, &r, mcur, dq, mprev);
                mprev = mcur;
                mcur = next;
            }
            const g = try gcdWith(L, gpa, acc, nb);
            if (isNontrivial(&g, nb)) return g;
            var gg = g;
            gg.deinit();
        }
    }
    return null;
}

fn order32(ctx: u32, item: u32) std.math.Order {
    return std.math.order(ctx, item);
}

/// a^-1 mod n for the plain residue `a`, or null when gcd(a, n) != 1
/// (extended Euclid; Knuth, TAOCP vol. 2, 4.5.2).
fn invert(comptime L: usize, gpa: Allocator, a: [L]u64, nb: *const Managed) Allocator.Error!?Managed {
    var r0 = try nb.clone();
    defer r0.deinit();
    var r1 = try Ring(L).toBig(gpa, a);
    defer r1.deinit();
    var t0 = try Managed.initSet(gpa, 0);
    defer t0.deinit();
    var t1 = try Managed.initSet(gpa, 1);
    defer t1.deinit();
    var q = try Managed.init(gpa);
    defer q.deinit();
    var rem = try Managed.init(gpa);
    defer rem.deinit();
    var tmp = try Managed.init(gpa);
    defer tmp.deinit();
    while (!r1.eqlZero()) {
        try Managed.divFloor(&q, &rem, &r0, &r1);
        std.mem.swap(Managed, &r0, &r1);
        std.mem.swap(Managed, &r1, &rem); // r1 = old r0 mod old r1
        try tmp.mul(&q, &t1);
        try tmp.sub(&t0, &tmp);
        std.mem.swap(Managed, &t0, &t1);
        std.mem.swap(Managed, &t1, &tmp);
    }
    if (r0.toConst().orderAgainstScalar(1) != .eq) return null;
    var res = try Managed.init(gpa);
    errdefer res.deinit();
    try Managed.divFloor(&q, &res, &t0, nb);
    return res;
}

/// The k-th root of `n` when n = m^k for some prime k (every prime factor of
/// n exceeds 2^11, so k < bits/11), else null.
fn perfectPowerRoot(gpa: Allocator, n: *const Managed) Allocator.Error!?Managed {
    const bits = n.bitCountAbs();
    var k: u32 = 2;
    while (k * 11 <= bits + 11) : (k += 1) {
        var prime = true;
        var d: u32 = 2;
        while (d * d <= k) : (d += 1) {
            if (k % d == 0) {
                prime = false;
                break;
            }
        }
        if (!prime) continue;
        var root = try Managed.init(gpa);
        errdefer root.deinit();
        var pw = try Managed.init(gpa);
        defer pw.deinit();
        var cand = try Managed.init(gpa);
        defer cand.deinit();
        var bitv = try Managed.init(gpa);
        defer bitv.deinit();
        // Build the root bit by bit from the top.
        var b: usize = bits / k + 1;
        while (true) {
            try bitv.set(1);
            try bitv.shiftLeft(&bitv, b);
            try cand.add(&root, &bitv);
            try pw.pow(&cand, k);
            if (pw.toConst().order(n.toConst()) != .gt) std.mem.swap(Managed, &root, &cand);
            if (b == 0) break;
            b -= 1;
        }
        try pw.pow(&root, k);
        if (pw.toConst().order(n.toConst()) == .eq) return root;
        root.deinit();
    }
    return null;
}
