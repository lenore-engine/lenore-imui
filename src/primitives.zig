const std = @import("std");
const res = @import("lenore-resources");
const canvas_mod = @import("canvas.zig");
const types = @import("types.zig");

const Canvas = canvas_mod.Canvas;
const Index = res.DrawIndex;
const PremultipliedColor = res.PremultipliedColor;
const Rect = res.Rect;
const UvRect = types.UvRect;
const Vertex = res.Vertex2D;

// Tessellation of the shapes a UI draws that a quad cannot express.
//
// Everything here reaches the arrays through `Canvas.addIndexed`, so a
// primitive is one submission that either lands whole or does not land: a
// tessellator never has to unwind its own partial write. Geometry is built in
// fixed stack arrays sized at compile time, which is what keeps a primitive
// allocation-free without an arena to hand it.

// Segments per quarter arc. A quarter arc of `n` segments departs from the true
// circle by at most `r * (1 - cos(pi / 4n))`, which at twelve segments is
// `0.00214 * r`: a twentieth of a pixel at a radius of 24.
//
// A sag well under a pixel is still seen. A round button 36 pixels across at
// four segments is a sixteen-sided polygon whose flats are a third of a pixel
// in from the circle, and the edge band, laid along them, misses the circle's
// coverage by up to 88/255 at a pixel; twelve segments bring that to 10/255.
// The figures are a model of this tessellation's band against the exact
// circle, sampled at every pixel centre.
//
// Fixed rather than derived from the radius. The vertex count is then a
// property of the shape and not of the resolution it is drawn at, so a frame
// costs the same on two displays, and the arrays below stay comptime-sized. A
// consumer that wants a 50-pixel radius changes this number.
const corner_segments = 12;

// Both ends of each quarter arc are sampled, which is what makes the four
// straight edges the chords between one corner's last vertex and the next
// corner's first. Dropping the far endpoint leaves 22.5 degrees of every corner
// unsampled and cuts the shape across it.
const corner_samples = corner_segments + 1;
const perimeter_count = corner_samples * 4;

// The unit circle sampled once, at compile time, in the order the perimeter is
// walked: the corners run top-left, top-right, bottom-right, bottom-left, and
// each spans a quarter turn from where the previous edge met it.
//
// Coordinates are the framebuffer's, so Y increases downward and the walk runs
// clockwise on screen. Nothing here depends on that: a draw list is not culled,
// having been built in one orientation with no back to face away.
const unit_offsets: [perimeter_count][2]f32 = blk: {
    const quarter = std.math.pi * 0.5;
    var result: [perimeter_count][2]f32 = undefined;
    for (0..4) |corner| {
        // The top-left corner opens at pi, where the left edge meets it, and
        // each later corner is a quarter turn further round.
        const start = std.math.pi + quarter * @as(f64, @floatFromInt(corner));
        for (0..corner_samples) |step| {
            const angle = start + quarter *
                @as(f64, @floatFromInt(step)) / @as(f64, corner_segments);
            result[corner * corner_samples + step] = .{
                @floatCast(@cos(angle)), @floatCast(@sin(angle)),
            };
        }
    }
    break :blk result;
};

// The edge is drawn as a band one pixel wide over which the colour falls to
// nothing: half a pixel inside the outline the shape is whole, half a pixel
// outside it is absent. A pixel's centre that the outline passes at distance
// `d` is then covered by `0.5 - d`, which is the share of a pixel an
// upright or level edge at that distance covers. On an edge that lies on a pixel boundary the
// band ends exactly at the centres of the two rows beside it, so an aligned
// side stays as sharp as a quad's.
//
// It is geometry rather than a shader's work, so the vertex and the pipeline
// are the ones every other draw uses, and the fall-off is the interpolation of
// a premultiplied colour toward a transparent one.
const edge_half_width = 0.5;

// Below this the arc lies inside a single pixel, so the fan would spend its
// vertices to draw the corners of a quad. It is also what keeps the inner ring's
// radius from going negative.
const min_visible_radius = 0.5;

// The middle, the ring where the shape is whole, the ring where it is gone.
const vertex_count = 1 + perimeter_count * 2;
// A fan to the first ring and a quad between the rings for every step.
const index_count = perimeter_count * 3 + perimeter_count * 6;

// A filled rectangle with rounded corners, as one indexed submission.
//
// The rectangle and the radius both enter from application code, so both are
// validated here and nothing downstream re-checks them. That is what makes the
// division by the extents below safe: an empty rectangle has already returned
// and a non-finite one has already been refused, so the width and the height
// are finite and above zero by the time they are a denominator.
//
// The radius is clamped to half the shorter side rather than refused when it
// exceeds it. A layout that shrinks a panel below twice its corner radius has
// produced a smaller panel, not a fault, and the shape that answers is the one
// whose corners have run together.
pub fn addRoundedRect(
    canvas: *Canvas,
    rect: Rect,
    corner_radius: f32,
    uv: UvRect,
    colour: PremultipliedColor,
    image: res.ImageHandle,
) canvas_mod.Error!void {
    if (!rect.isValid()) return error.InvalidGeometry;
    if (!std.math.isFinite(corner_radius) or corner_radius < 0) return error.InvalidGeometry;
    if (rect.isEmpty()) return;

    const radius = @min(corner_radius, @min(rect.width, rect.height) * 0.5);
    if (radius < min_visible_radius) return canvas.addQuad(rect, uv, colour, image);
    comptime std.debug.assert(min_visible_radius >= edge_half_width);

    const centres = [4][2]f32{
        .{ rect.x + radius, rect.y + radius },
        .{ rect.x + rect.width - radius, rect.y + radius },
        .{ rect.x + rect.width - radius, rect.y + rect.height - radius },
        .{ rect.x + radius, rect.y + rect.height - radius },
    };

    // A fan around the middle out to the inner ring, then the band between
    // the rings. A fan is the cheapest tessellation of a convex shape and the
    // shape is convex for every radius this accepts.
    var vertices: [vertex_count]Vertex = undefined;
    var indices: [index_count]Index = undefined;

    vertices[0] = .{
        .position = .{ rect.x + rect.width * 0.5, rect.y + rect.height * 0.5 },
        .uv = .{ (uv.u0 + uv.u1) * 0.5, (uv.v0 + uv.v1) * 0.5 },
        .colour = colour,
    };
    for (unit_offsets, 0..) |offset, step| {
        const centre = centres[step / corner_samples];
        // The unit offset is the outline's normal at this sample, on the arcs
        // and at the points where a straight side leaves them alike, so both
        // rings are the outline moved along it.
        const rings = [2]struct { radius: f32, colour: PremultipliedColor }{
            .{ .radius = radius - edge_half_width, .colour = colour },
            .{ .radius = radius + edge_half_width, .colour = .transparent },
        };
        for (rings, 0..) |ring, which| {
            const x = centre[0] + offset[0] * ring.radius;
            const y = centre[1] + offset[1] * ring.radius;
            // The outer ring lies outside the rectangle, and the image is not
            // to be read past the sub-image it was given.
            const across = std.math.clamp((x - rect.x) / rect.width, 0, 1);
            const down = std.math.clamp((y - rect.y) / rect.height, 0, 1);
            vertices[1 + which * perimeter_count + step] = .{
                .position = .{ x, y },
                .uv = .{
                    uv.u0 + across * (uv.u1 - uv.u0),
                    uv.v0 + down * (uv.v1 - uv.v0),
                },
                .colour = ring.colour,
            };
        }

        const next = (step + 1) % perimeter_count;
        const inner: Index = @intCast(1 + step);
        const inner_next: Index = @intCast(1 + next);
        const outer: Index = @intCast(1 + perimeter_count + step);
        const outer_next: Index = @intCast(1 + perimeter_count + next);

        // Every triangle of the fan takes the middle and one edge of the inner
        // ring, the last wrapping to the first so the ring closes.
        indices[step * 3 + 0] = 0;
        indices[step * 3 + 1] = inner;
        indices[step * 3 + 2] = inner_next;

        const band = perimeter_count * 3 + step * 6;
        indices[band + 0] = inner;
        indices[band + 1] = outer;
        indices[band + 2] = outer_next;
        indices[band + 3] = inner;
        indices[band + 4] = outer_next;
        indices[band + 5] = inner_next;
    }

    // At the largest radius the shape accepts, two corners meet on the shorter
    // side and the edge between them is a chord of zero length. The triangles
    // over it have no area and rasterise nothing, which is cheaper than a
    // branch that would find them.
    return canvas.addIndexed(&vertices, &indices, image);
}
