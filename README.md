# lenore-imui

A retained UI keeps a tree of widget objects and spends its life keeping that tree in sync with the application's state. An immediate-mode UI keeps no tree: the application calls a function for every widget every frame, and the call *is* the widget. Most immediate-mode UIs then route a click against the layout of the previous frame, because this frame's layout does not exist yet when the click arrives. That is one frame late, and it is the frame the user notices. `lenore-imui` splits the frame in three so that every event is routed against the frame it lands in.

It is part of [Lenore](https://github.com/lenore-engine/lenore), and it names no graphics API. It writes a two-dimensional draw list in `lenore-resources` declarations, which is its one sibling dependency and the reason a renderer can draw its output without ever naming it.

---

## Three passes over the same calls

```zig
// 1. Register: every widget states its rectangle. Nothing is drawn.
try ui.beginFrame(window);
try ui.register(.{ .string = "save" }, save_rect, .{ .focusable = true });

// 2. Route: the frame's events, against the complete set of regions.
try ui.beginRouting();
for (events) |event| _ = try ui.routeEvent(event);
try ui.finishRouting();

// 3. Draw: every widget reads what routing decided and draws itself.
if (try ui.button(.{ .string = "save" }, save_rect, style, true)) save();
```

The caller walks the same widget structure in the first and third passes. Routing in the middle is the reason there are three passes instead of one: a click has to be resolved against the whole painter's order, and half of it is not an order. Each pass is a state the context carries, and every entry point checks it. Routing against a half-built frame is not something the caller has to remember to avoid.

Resolution is one rule: a region registered later is drawn over an earlier one, so the last match is on top. The hit test scans backwards and stops at the first hit.

---

## Identity without a tree

A widget is a call, so it has nothing to be identified by except where it sits in the calls around it. `pushId` scopes a key under its parent's identity. Two buttons both labelled "Delete" are distinct as long as their scopes are, and each stays stable from frame to frame as long as the structure does. A key is hashed where it is passed and its bytes are not kept, so a label built in a scratch buffer can be released on the next line.

Nothing checks that the register and draw passes walked the same way, because that would require keeping the tree this module exists to avoid. A pass that walked differently asks for an identity the frame never registered, and it gets `error.UnknownId`, never another widget's result.

Across frames, the module keeps only what an interaction is about: which widget holds the pointer, which has the keyboard, and where a drag began.

---

## No allocator

The draw-list builder, `Canvas`, owns no memory. Every array it writes is a slice the caller supplies. The engine gives it a mapped ring the GPU reads directly, and a test gives it a stack array, with the same code between them. Vertex and index memory is written and never read back. It is expected to be memory the device reads, which is not memory to run a read-modify-write over.

The layout solver is flat the same way. Nodes are one array and edges another, so a parent names its children by a range. Measurement is one pass bottom-up and placement one pass top-down over a precomputed order, with no allocator and no recursion.

Widget styles are premultiplied colour. A theme is written once and drawn every frame, so converting at draw time would put a transfer function on the per-frame path for a value that never changes.

---

## Widgets

Labels, buttons, checkboxes, sliders, splitters, single-line text fields, multi-line text areas with undo, dropdowns, tabs, tooltips and scroll areas. Each is a function of its rectangle, its style and what this frame's input did to its region. No widget holds state or an identity of its own, so the same function serves one widget and a list of two hundred. State that must outlive a frame, such as a text field's caret or a dropdown's open list, is a value the caller owns and passes in.

Text arrives shaped. imui draws glyph runs in `lenore-resources` types and never links a font library. Shaping is the caller's job, usually done with [`lenore-text`](https://github.com/lenore-engine/lenore-text).

---

## Building

Zig 0.17.1. No C dependency.

```sh
zig build test
```

As a dependency:

```sh
zig fetch --save git+https://github.com/lenore-engine/lenore-imui
```

```zig
const imui = b.dependency("lenore_imui", .{ .target = target, .optimize = optimize });
module.addImport("lenore-imui", imui.module("lenore-imui"));
```

## Licence

BSD-3-Clause; see [`LICENSE`](LICENSE).
