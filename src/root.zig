// Immediate-mode UI: per-frame region registration, event routing, drawing.
//
// It names no graphics API. What it shares with whoever draws its output is the
// two-dimensional draw list vocabulary in `lenore-resources` — the vertex, the
// draw command, the clip rectangle and the image handle — which both sides name
// and neither owns. Everything below is either the authoring side of that
// vocabulary or the code that writes a list in it.

const canvas = @import("canvas.zig");
const hit_test = @import("hit_test.zig");
const id_stack = @import("id_stack.zig");
const input = @import("input.zig");
const layout = @import("layout.zig");
const primitives = @import("primitives.zig");
const text = @import("text.zig");
const types = @import("types.zig");
const widget_context = @import("widget_context.zig");
const widgets = @import("widgets.zig");

pub const Canvas = canvas.Canvas;
pub const CanvasError = canvas.Error;
pub const CanvasInitError = canvas.InitError;
pub const Checkpoint = canvas.Checkpoint;

pub const Id = id_stack.Id;
pub const IdKey = id_stack.Key;
pub const IdStack = id_stack.Stack;
pub const IdStackError = id_stack.Error;

pub const Region = hit_test.Region;
pub const hitTest = hit_test.hitTest;
pub const hitTestScrollable = hit_test.hitTestScrollable;

pub const ButtonAction = input.ButtonAction;
pub const Edit = input.Edit;
pub const EditKey = input.EditKey;
pub const Event = input.Event;
pub const InputContext = input.Context;
pub const InputError = input.Error;
pub const Interaction = input.Interaction;
pub const Key = input.Key;
pub const KeyAction = input.KeyAction;
pub const KeyEvent = input.KeyEvent;
pub const LookupSlot = input.LookupSlot;
pub const PointerButton = input.PointerButton;
pub const PointerButtonEvent = input.PointerButtonEvent;
pub const Token = input.Token;

pub const Arrangement = layout.Arrangement;
pub const Constraints = layout.Constraints;
pub const CrossAlignment = layout.CrossAlignment;
pub const Dimension = layout.Dimension;
pub const LayoutError = layout.Error;
pub const LayoutNode = layout.Node;
pub const LayoutTree = layout.Tree;
pub const LogicalSize = types.LogicalSize;
pub const MainAlignment = layout.MainAlignment;
pub const NodeIndex = layout.NodeIndex;
pub const Padding = layout.Padding;
pub const Workspace = layout.Workspace;
pub const solveLayout = layout.solve;

// The authoring side of the solver, as a namespace, because the three names
// mean nothing apart: `Layout.define` takes what `Layout.branch` and
// `Layout.leaf` build and nothing else. It re-exports none of the types above,
// so there is still one spelling of `Arrangement`.
pub const Layout = struct {
    pub const define = layout.define;
    pub const branch = layout.branch;
    pub const leaf = layout.leaf;
};

pub const addRoundedRect = primitives.addRoundedRect;
pub const addGlyphs = text.addGlyphs;

pub const ButtonStyle = widgets.ButtonStyle;
pub const CheckboxStyle = widgets.CheckboxStyle;
pub const Label = widgets.Label;
pub const LabelStyle = widgets.LabelStyle;
pub const SliderRange = widgets.SliderRange;
pub const SliderStyle = widgets.SliderStyle;
pub const SplitterStyle = widgets.SplitterStyle;
pub const TextFieldState = widgets.TextFieldState;
pub const TextFieldStyle = widgets.TextFieldStyle;
pub const WidgetError = widgets.Error;
pub const advanceTo = widgets.advanceTo;
pub const applyEdits = widgets.applyEdits;
pub const caretScroll = widgets.caretScroll;
pub const drawButton = widgets.drawButton;
pub const drawCheckbox = widgets.drawCheckbox;
pub const drawLabel = widgets.drawLabel;
pub const drawSlider = widgets.drawSlider;
pub const drawSplitter = widgets.drawSplitter;
pub const drawTextField = widgets.drawTextField;
pub const labelBaseline = widgets.labelBaseline;
pub const offsetAt = widgets.offsetAt;
pub const scrollOffset = widgets.scrollOffset;
pub const textFieldLine = widgets.textFieldLine;
pub const sliderFraction = widgets.sliderFraction;
pub const sliderValue = widgets.sliderValue;

pub const RegionOptions = widget_context.RegionOptions;
pub const WidgetContext = widget_context.Context;
pub const WidgetContextError = widget_context.Error;

pub const ConversionError = types.ConversionError;
pub const LogicalRect = types.LogicalRect;
pub const Point = types.Point;
pub const ScaleFactor = types.ScaleFactor;
pub const SrgbColor = types.SrgbColor;
pub const UvRect = types.UvRect;

const text_area = @import("text_area.zig");
pub const TextAreaState = text_area.TextAreaState;
pub const TextAreaStyle = text_area.TextAreaStyle;
pub const UndoEntry = text_area.UndoEntry;
pub const AreaLine = text_area.AreaLine;
pub const ColourSpan = text_area.ColourSpan;
pub const LineRange = text_area.LineRange;
pub const applyAreaEdits = text_area.applyAreaEdits;
pub const drawTextArea = text_area.drawTextArea;
pub const updateAreaView = text_area.updateAreaView;
pub const areaVisibleLines = text_area.areaVisibleLines;
pub const areaContentRect = text_area.areaContentRect;
pub const drawTextAreaLines = text_area.drawTextAreaLines;
pub const TextAreaError = text_area.Error;

const dropdown = @import("dropdown.zig");
pub const DropdownState = dropdown.DropdownState;
pub const DropdownStyle = dropdown.DropdownStyle;
pub const dropdownListRect = dropdown.dropdownListRect;
pub const updateDropdown = dropdown.updateDropdown;
pub const drawDropdownButton = dropdown.drawDropdownButton;
pub const drawDropdownList = dropdown.drawDropdownList;

const tooltip = @import("tooltip.zig");
pub const TooltipState = tooltip.TooltipState;
pub const TooltipTiming = tooltip.TooltipTiming;
pub const TooltipStyle = tooltip.TooltipStyle;
pub const tooltip_delay_ns = tooltip.tooltip_delay_ns;
pub const updateTooltip = tooltip.updateTooltip;
pub const tooltipRect = tooltip.tooltipRect;
pub const drawTooltip = tooltip.drawTooltip;

const tabs = @import("tabs.zig");
pub const TabsStyle = tabs.TabsStyle;
pub const updateTabs = tabs.updateTabs;
pub const drawTabs = tabs.drawTabs;

const scroll_area = @import("scroll_area.zig");
pub const ScrollAreaStyle = scroll_area.ScrollAreaStyle;
pub const ScrollAreaState = scroll_area.ScrollAreaState;
pub const ScrollAreaGeometry = scroll_area.ScrollAreaGeometry;
pub const ScrollAreaInput = scroll_area.ScrollAreaInput;
pub const scrollThumbLength = scroll_area.scrollThumbLength;
pub const scrollDragOffset = scroll_area.scrollDragOffset;
pub const scrollAreaGeometry = scroll_area.scrollAreaGeometry;
pub const updateScrollArea = scroll_area.updateScrollArea;
pub const drawScrollArea = scroll_area.drawScrollArea;
pub const DropdownError = dropdown.Error;
pub const TabsError = tabs.Error;
