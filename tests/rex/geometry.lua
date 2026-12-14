local actions = {}
local ctx = { session_id = "session:test", block_id = "block:test" }
local layer = {
  layer_id = "layer:test",
  kind = "tiled",
  blocks = { { block_id = ctx.block_id } },
  bounds = { 0.10, 0.10, 0.50, 0.50 },
}
local queued, resized
rex = {
  action = function(spec) actions[spec.name] = spec.run end,
  client = {
    queue = function(name, args) queued = { name = name, args = args } end,
  },
  session = {
    view = function(args)
      assert(args.session_id == ctx.session_id)
      return { windows = { { layers = { layer } } } }
    end,
    resize_layer = function(args)
      assert(args.session_id == ctx.session_id and args.layer_id == layer.layer_id)
      resized = args.bounds
      return true
    end,
  },
}

dofile("rex/modules/geometry.lua")({
  copy_bounds = function(bounds) return { unpack(bounds) } end,
})
local adjust = assert(actions.adjust_pane_geometry)

adjust(ctx, { direction = "right", amount = 5, operation = "move" })
assert(queued == nil and resized == nil, "Move must leave a tiled pane unchanged")
adjust(ctx, { direction = "right", amount = 15, operation = "resize" })
assert(queued.name == "pane.resize" and queued.args.direction == "right" and queued.args.amount == 15)
assert(resized == nil)

local function check_bounds(x, y, width, height)
  for index, expected in ipairs({ x, y, width, height }) do
    assert(math.abs(resized[index] - expected) < 1e-9)
  end
end

layer.kind, queued = "floating", nil
adjust(ctx, { direction = "right", amount = 5, operation = "resize" })
assert(queued == nil)
check_bounds(0.10, 0.10, 0.55, 0.50)
adjust(ctx, { direction = "right", amount = 5, operation = "move" })
assert(queued == nil)
check_bounds(0.15, 0.10, 0.50, 0.50)
print("geometry ok: resize both layouts, move only floats")
