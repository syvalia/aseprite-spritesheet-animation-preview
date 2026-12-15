-- Aseprite Spritesheet Animation Player v1.3


-- REFERENCES -- 
local spritesheet -- The active document this script is locked to (set at launch)
local dlg
local dlgDuration
local timer
local click_timer
local listener
local sprite_listener

-- CONFIGURATION  --
-- (Can be modified)
    local zoom = 5 -- Default zoom level at start up. Can be changed via the UI slider or mouse scroll wheel
    local options_is_collapsed = false -- If true, the options are hidden at start up
    local frame_X, frame_Y = 0,0 -- Set default area at top-left most of the spritesheet at start up. Can be changed via set start frame button in the UI
    local frame_width, frame_height = 16,16 -- Default frame size 
    local frame_count = 3 --Default number of animation frames at start up (minimum 2). Can be changed via frame count input field in the UI
    local frame_count_maximum = 8 -- Maximum frame cap. Adjust to higher value but custom duration window layout breaks if more than 12.
    local animation_vertical = false -- If enabled, spritesheet frames are laid out top to bottom (Vertical layout). Disabled by default for left to right (Horizontal layout). Can be changed via the Layout radio buttons in the UI
    local animation_mirror_flip = false -- If enabled (and ping-pong is also enabled), mirrors the frame horizontally during the ping-pong reverse. Disabled by default
    local animation_fps = 8 -- Default playback speed in frames per second (1 to animation_fps_maximum). Can be changed via the FPS slider
    local animation_fps_maximum = 24 -- Adjust default cap for FPS if needed
    local animation_fps_custom = false -- If enabled, each frame plays at the FPS slider value multiplied by its own speed from the Custom window, and the FPS slider is disabled. Disabled by default but can be toggled in the UI
    local animation_loop = true -- Repeats animation forever until disabled. Enabled by default but can be toggled in the UI
    local animation_pingpong = false -- Repeats the animation back and forth if enabled. Disabled by default but can be toggled in the UI
    local canvas_size = 128 -- Width and height of the preview canvas

  
-- (Do not modify)
    local frame_count_minimum = 2
    local animation_order = 1 
    local is_playing = false
    local dialog_duration_is_showing = false
    local dialog_duration_is_updating = false
    local frame_current = 0
    local pan_x, pan_y = 0, 0 
    local dragging, drag_x, drag_y = false, 0, 0
    local click_pending, click_x, click_y = false, 0, 0
    local double_click_time = 0.35
    frame_count = math.max(frame_count_minimum, math.min(frame_count_maximum, frame_count))
    local frame_percent = {}
    for i = 1, frame_count_maximum do
      frame_percent[i] = 100
    end
    local timer_fps = animation_fps

local OPTION_IDS = {
  "option_layout_label",
  "option_layout_horizontal",
  "option_layout_vertical",
  "option_animation_label",
  "option_animation_loop",
  "option_animation_pingpong",
  "option_animation_mirror_flip",
  "option_frame_count_label",
  "option_frame_count",
  "option_frame_duration",
  "option_animation_fps_label",
  "option_animation_fps",
  "option_animation_fps_custom",
  "option_zoom_label",
  "option_zoom",
}

-----------------------------------------------------------------------
-- FUNCTIONS: MAINTAIN DIALOG SIZE --
-----------------------------------------------------------------------
local function keep_dialog_size(fn, target)
  target = target or dlg
  if not target then
    fn()
    return
  end

  local before = target.bounds
  fn()
  local after = target.bounds

  if after.x ~= before.x or after.y ~= before.y
     or after.width ~= before.width or after.height ~= before.height then
    target.bounds = Rectangle(before.x, before.y, before.width, before.height)
  end
end

local function sprite_is_open()
  if not spritesheet then return false end
  local ok, found = pcall(function()
    for _, s in ipairs(app.sprites) do
      if s == spritesheet then return true end
    end
    return false
  end)
  return ok and found
end

-- Filename of the active document (shortened if too long)
local MAX_FILENAME_LENGTH = 32
local function get_document_name()
  local name = "Untitled"
  if spritesheet and spritesheet.filename and spritesheet.filename ~= "" then
    name = app.fs.fileName(spritesheet.filename)
  end

  -- Cut by characters (not bytes) so non-English names are never split mid-character
  local length = utf8.len(name) or #name
  if length > MAX_FILENAME_LENGTH then
    local cut = utf8.len(name) and utf8.offset(name, MAX_FILENAME_LENGTH - 2) - 1 or MAX_FILENAME_LENGTH - 3
    name = name:sub(1, cut) .. "..."
  end
  return name
end

local function update_document_name()
  if not dlg then return end
  keep_dialog_size(function()
    dlg:modify{ id="filename_label", text=get_document_name() }
  end)
end

-- Helper text showing frame size and frame count
local function get_helper_text()
  return string.format(
    "Frame size: %dx%d | Frames: %d",
    frame_width,
    frame_height,
    frame_count
  )
end

local function update_helper_text()
  keep_dialog_size(function()
    dlg:modify{ id="helper_label", text=get_helper_text() }
  end)
end

-----------------------------------------------------------------------
-- FUNCTION: FIXED-WIDTH OPTION LABELS --
-----------------------------------------------------------------------
local OPTION_LABEL_WIDTH = 56 -- Width of the label area (increase if text is cut off)
local OPTION_LABEL_HEIGHT = 12
local POPUP_FRAME_COLUMN_WIDTH = 48
local POPUP_FPS_COLUMN_WIDTH = 36

local function option_label_canvas(id, text, width)
  return {
    id = id,
    width = width or OPTION_LABEL_WIDTH,
    height = OPTION_LABEL_HEIGHT,
    hexpand = false,
    vexpand = false,
    onpaint = function(ev)
      local gc = ev.context
      local c = app.theme.color.text
      gc.color = c
      local label = type(text) == "function" and text() or text
      local size = gc:measureText(label)
      gc:fillText(label, 0, math.floor((gc.height - size.height) / 2))
      gc.color = Color{ r=c.red, g=c.green, b=c.blue, a=110 }
      gc:fillRect(Rectangle(gc.width - 1, 1, 1, gc.height - 2))
    end
  }
end

local POPUP_ROW_HEIGHT = 22

local function option_columns_canvas(id, columns)
  local total = 0
  for _, col in ipairs(columns) do total = total + col.width end
  return {
    id = id,
    width = total,
    height = POPUP_ROW_HEIGHT,
    hexpand = false,
    vexpand = false,
    onpaint = function(ev)
      local gc = ev.context
      local c = app.theme.color.text
      local x = 0
      for _, col in ipairs(columns) do
        gc.color = c
        local label = type(col.text) == "function" and col.text() or col.text
        local size = gc:measureText(label)
        gc:fillText(label, x, math.floor((gc.height - size.height) / 2))
        x = x + col.width
        if col.divider ~= false then
          gc.color = Color{ r=c.red, g=c.green, b=c.blue, a=110 }
          gc:fillRect(Rectangle(x - 1, 0, 1, gc.height))
        end
      end
    end
  }
end

-- Full-width horizontal divider
local function divider_canvas(id)
  return {
    id = id,
    height = 7,
    hexpand = true,
    vexpand = false,
    onpaint = function(ev)
      local gc = ev.context
      local c = app.theme.color.text
      gc.color = Color{ r=c.red, g=c.green, b=c.blue, a=170 }
      gc:fillRect(Rectangle(0, math.floor(gc.height / 2), gc.width, 1))
    end
  }
end

local function centered_text_canvas(id, text, width)
  return {
    id = id,
    width = width,
    height = POPUP_ROW_HEIGHT,
    hexpand = false,
    vexpand = false,
    onpaint = function(ev)
      local gc = ev.context
      gc.color = app.theme.color.text
      local label = type(text) == "function" and text() or text
      local size = gc:measureText(label)
      gc:fillText(
        label,
        math.floor((gc.width - size.width) / 2),
        math.floor((gc.height - size.height) / 2)
      )
    end
  }
end

-----------------------------------------------------------------------
-- FUNCTION: SHOW / HIDE PLAYBACK CONTROLS --
-----------------------------------------------------------------------
local function set_playing_ui(playing)
  if not dlg then return end
  keep_dialog_size(function()
    dlg:modify{ id="play", text = playing and "Stop" or "Play" }
    dlg:modify{ id="previous", visible = not playing }
    dlg:modify{ id="next", visible = not playing }
  end)
end

local function get_custom_fps(index)
  return math.min(animation_fps_maximum, animation_fps * frame_percent[index] / 100)
end

local function get_frame_fps()
  if animation_fps_custom then
    return get_custom_fps(frame_current + 1)
  end
  return animation_fps
end

local function apply_frame_interval()
  if not timer then return end

  local fps = get_frame_fps()
  if fps == timer_fps then return end

  timer_fps = fps
  local was_running = timer.isRunning
  if was_running then timer:stop() end
  timer.interval = 1.0 / fps
  if was_running then timer:start() end
end

local function set_fps(value)
  animation_fps = math.max(1, math.min(animation_fps_maximum, math.floor(value + 0.5)))
  apply_frame_interval()
end

-- FPS slider is grayed out while custom FPS is enabled, the Custom button is grayed out while it is disabled
local function update_fps_custom_state()
  if not dlg then return end
  dlg:modify{ id="option_animation_fps", enabled=not animation_fps_custom }
  dlg:modify{ id="option_frame_duration", enabled=animation_fps_custom }
end

-- Mirror-Flip is grayed out until Ping-Pong is enabled
local function update_mirror_flip_state()
  if not dlg then return end
  dlg:modify{ id="option_animation_mirror_flip", enabled=animation_pingpong }
end

-----------------------------------------------------------------------
-- FUNCTION: SHOW / HIDE OPTIONS-
-----------------------------------------------------------------------
local function apply_options_visibility()
  local visible = not options_is_collapsed
  for _, id in ipairs(OPTION_IDS) do
    dlg:modify{ id=id, visible=visible }
  end

  dlg:modify{
    id="collapse_toggle", 
    text = options_is_collapsed and "Show Options" or "Hide Options"
  }
end

local function toggle_options()
  options_is_collapsed = not options_is_collapsed
  keep_dialog_size(apply_options_visibility)
end
-----------------------------------------------------------------------
-- FUNCTION: SET START FRAME FROM SELECTION --
-----------------------------------------------------------------------
local function get_start_frame()
  if not sprite_is_open() then
    app.alert("The file this script was opened with is no longer open! Please re-run the script with a new file.")
    return
  end

  local frame_selection = spritesheet.selection
  if frame_selection.isEmpty then
    app.alert("Make a selection using the marquee tool!")
    return
  end

  local bounds = frame_selection.bounds
  frame_X, frame_Y, frame_width, frame_height = bounds.x, bounds.y, bounds.width, bounds.height
  update_helper_text()
  dlg:repaint()
end
-----------------------------------------------------------------------
-- FUNCTION: ANIMATION FRAME UPDATE --
-----------------------------------------------------------------------
local function stop_animation()
  local was_playing = is_playing

  if timer then timer:stop() end
  is_playing = false
  frame_current = 0
  animation_order = 1

  if was_playing then set_playing_ui(false) end
end

-- Manual stepping (prev/next buttons)
local function step_frame(step)
  frame_current = frame_current + step

  if frame_current > frame_count - 1 then
    frame_current = 0
  elseif frame_current < 0 then
    frame_current = frame_count - 1
  end
end

local function update_loop()
  frame_current = frame_current + animation_order
  if animation_pingpong then
    if frame_current >= frame_count - 1 then
      animation_order = -1
    elseif frame_current <= 0 then
      if animation_loop then
        animation_order = 1
      else
        stop_animation()
      end
    end
    return
  end

  if frame_current >= frame_count then
    if animation_loop then
      frame_current = 0
    else
      stop_animation()
    end
  elseif frame_current < 0 then
    if animation_loop then
      frame_current = frame_count - 1
    else
      stop_animation()
    end
  end
end

local function on_tick()
  -- Stop animation if file is closed
  if not sprite_is_open() then
    stop_animation()
    return
  end

  update_loop()
  apply_frame_interval()
  dlg:repaint()
end

local function play_animation()
  if is_playing then return end
  if not timer then
    timer = Timer{ interval = 1.0 / animation_fps, ontick = on_tick }
    timer_fps = animation_fps
  end

  animation_order = 1
  apply_frame_interval()
  timer:start()
  is_playing = true
  set_playing_ui(true)
end
-----------------------------------------------------------------------
-- DIALOG: POP-UP SETTINGS --
-----------------------------------------------------------------------
local FRAME_PERCENTS = { 25, 50, 75, 100, 125, 150, 175, 200 }

local POPUP_STEPPER_VALUE_WIDTH = 48
local POPUP_STEPPER_BUTTON_PADDING = 2
local function stepper_button_text(symbol)
  local pad = string.rep(" ", POPUP_STEPPER_BUTTON_PADDING)
  return pad .. symbol .. pad
end

local function percent_index(percent)
  for idx, value in ipairs(FRAME_PERCENTS) do
    if value == percent then return idx end
  end
  return 1
end

local function get_multiplier_text(i)
  return string.format("%.2fx", frame_percent[i] / 100)
end

-- Grays out "-" / "+" at the first / last multiplier
local function update_stepper(i)
  local idx = percent_index(frame_percent[i])
  dlgDuration:modify{ id="duration_minus_" .. i, enabled = idx > 1 }
  dlgDuration:modify{ id="duration_plus_" .. i, enabled = idx < #FRAME_PERCENTS }
end

local function step_frame_percent(i, direction)
  local idx = percent_index(frame_percent[i]) + direction
  idx = math.max(1, math.min(#FRAME_PERCENTS, idx))
  frame_percent[i] = FRAME_PERCENTS[idx]
  apply_frame_interval()
  update_stepper(i)
  dlgDuration:repaint()
end

local function update_dialog_duration_global()
  if not dialog_duration_is_showing then return end

  dialog_duration_is_updating = true
  dlgDuration:modify{ id="duration_global_slider", value=animation_fps }
  dialog_duration_is_updating = false
  dlgDuration:repaint()
end

local function create_dialog_duration()
  dlgDuration = Dialog{
    title = "Custom Frame Duration",
    onclose = function()
      dialog_duration_is_showing = false
    end
  }

  dlgDuration
  :canvas(option_columns_canvas("duration_global_cols", {
    { text = "Global", width = POPUP_FRAME_COLUMN_WIDTH, divider = false },
    { text = function() return string.format("%g", animation_fps) end, width = POPUP_FPS_COLUMN_WIDTH, divider = false },
  }))
  :samerow()
  :slider{
    id="duration_global_slider",
    min=1, max=animation_fps_maximum, value=animation_fps,
    onchange = function(ev)
      if dialog_duration_is_updating then return end

      set_fps(dlgDuration.data["duration_global_slider"])
      keep_dialog_size(function()
        dlg:modify{ id="option_animation_fps", value=animation_fps }
      end)
      dlgDuration:repaint()
    end
  }
  :newrow()
  :canvas(divider_canvas("duration_global_divider"))
  :newrow()
  :canvas(option_columns_canvas("duration_heading_cols", {
    { text = "Frame", width = POPUP_FRAME_COLUMN_WIDTH, divider = false },
    { text = "FPS", width = POPUP_FPS_COLUMN_WIDTH, divider = false },
  }))
  :samerow()
  :label{ text="FPS multiplier" }
  :newrow()

  for i = 1, frame_count do
    dlgDuration
    :canvas(option_columns_canvas("duration_row_cols_" .. i, {
      { text = tostring(i), width = POPUP_FRAME_COLUMN_WIDTH, divider = false },
      { text = function() return string.format("%g", get_custom_fps(i)) end, width = POPUP_FPS_COLUMN_WIDTH, divider = false },
    }))
    :samerow()

    local idx = percent_index(frame_percent[i])
    dlgDuration
    :button{
      id="duration_minus_" .. i,
      text=stepper_button_text("-"),
      hexpand=false,
      enabled = idx > 1,
      onclick = function() step_frame_percent(i, -1) end
    }
    :samerow()
    :canvas(centered_text_canvas(
      "duration_value_" .. i,
      function() return get_multiplier_text(i) end,
      POPUP_STEPPER_VALUE_WIDTH
    ))
    :samerow()
    :button{
      id="duration_plus_" .. i,
      text=stepper_button_text("+"),
      hexpand=false,
      enabled = idx < #FRAME_PERCENTS,
      onclick = function() step_frame_percent(i, 1) end
    }

    dlgDuration:newrow()
  end
end

local function refresh_dialog_duration()
  if not dialog_duration_is_showing then return end

  local bounds = dlgDuration.bounds
  dlgDuration:close()
  create_dialog_duration()
  dialog_duration_is_showing = true
  dlgDuration:show{ wait=false }
  dlgDuration.bounds = Rectangle(bounds.x, bounds.y, bounds.width, dlgDuration.bounds.height)
end

local function toggle_dialog_duration()
  if dialog_duration_is_showing then
    dlgDuration:close()
  else
    create_dialog_duration()
    dialog_duration_is_showing = true
    dlgDuration:show{ wait=false }
  end
end

-----------------------------------------------------------------------
-- DIALOG: CANVAS --
-----------------------------------------------------------------------
local function create_viewport()
  dlg = Dialog{
    title = "Spritesheet Animation Player",
    onclose = function()
      if timer then timer:stop() end
      if click_timer then click_timer:stop() end
      dlgDuration:close()
      if listener then app.events:off(listener) end
      if sprite_listener then
        pcall(function() spritesheet.events:off(sprite_listener) end)
      end
    end
  }

  click_timer = Timer{
    interval = double_click_time,
    ontick = function()
      click_pending = false
      click_timer:stop()
    end
  }

  dlg:canvas{
    id = "viewport",
    width = canvas_size,
    height = canvas_size,
    hexpand = true,
    vexpand = true,
    onpaint = function(ev)
      local gc = ev.context

      -- Stop playing if the file is closed
      if not sprite_is_open() then
        stop_animation()
        return
      end

      local dst_width = frame_width * zoom
      local dst_height = frame_height * zoom
      -- Centered in the canvas, shifted by the pan offset, snapped to whole pixels
      local center_x = math.floor((gc.width - dst_width) / 2 + pan_x)
      local center_y = math.floor((gc.height - dst_height) / 2 + pan_y)

      local srcRect
      if animation_vertical then
        srcRect = Rectangle(
          frame_X,
          frame_Y + frame_height * frame_current,
          frame_width,
          frame_height
        )
      else
        srcRect = Rectangle(
          frame_X + frame_width * frame_current,
          frame_Y,
          frame_width,
          frame_height
        )
      end

      local dstRect = Rectangle(center_x, center_y, dst_width, dst_height)

      if animation_mirror_flip and animation_pingpong and animation_order == -1 then
        local full_image = Image(spritesheet)
        local frame_image = Image(full_image, srcRect)
        frame_image:flip()
        gc:drawImage(frame_image, frame_image.bounds, dstRect)
      else
        gc:drawImage(Image(spritesheet), srcRect, dstRect)
      end
    end,

    onwheel = function(ev)
      zoom = math.min(50, math.max(1, zoom + ev.deltaY))
      dlg:modify{id="option_zoom", value = zoom}
      dlg:repaint()
    end,

    -- PAN: Hold left mouse button and drag on the canvas
    -- RESET PAN: Double-click on the canvas
    onmousedown = function(ev)
      if ev.button ~= MouseButton.LEFT then return end

      if click_pending
         and math.abs(ev.x - click_x) <= 4
         and math.abs(ev.y - click_y) <= 4 then
        click_pending = false
        click_timer:stop()
        dragging = false
        pan_x, pan_y = 0, 0
        dlg:repaint()
        return
      end

      click_pending = true
      click_x, click_y = ev.x, ev.y
      click_timer:start()

      dragging = true
      drag_x, drag_y = ev.x, ev.y
    end,

    onmousemove = function(ev)
      if dragging then
        pan_x = pan_x + (ev.x - drag_x)
        pan_y = pan_y + (ev.y - drag_y)
        drag_x, drag_y = ev.x, ev.y
        dlg:repaint()
      end
    end,

    onmouseup = function(ev)
      dragging = false
    end
  }
  -----------------------------------------------------------------------
  -- FILENAME + HELPER TEXT: FRAME SIZE + FRAME COUNT --
  -----------------------------------------------------------------------
  :newrow()
  :label{ id="filename_label", text=get_document_name() }
  :newrow()
  :label{ id="helper_label", text=get_helper_text() }
  -----------------------------------------------------------------------
  -- ROW 1: PLAYBACK CONTROLS --
  -----------------------------------------------------------------------
  :newrow()
  :button{
    id = "previous",
    text = "<",
    hexpand = false,
    onclick = function(ev)
      keep_dialog_size(function()
        step_frame(-1)
        dlg:repaint()
      end)
    end
  }
  :button{
    id = "play",
    text = "Play",
    onclick = function(ev)
      if is_playing then
        stop_animation()
        dlg:repaint()
      else
        play_animation()
      end
    end
  }
  :button{
    id = "next",
    text = ">",
    hexpand = false,
    onclick = function(ev)
      keep_dialog_size(function()
        step_frame(1)
        dlg:repaint()
      end)
    end
  }
  -----------------------------------------------------------------------
  -- ROW 2: SET START FRAME + HIDE OPTIONS --
  -----------------------------------------------------------------------
  :newrow()
  :button{
    id = "playback_set",
    text = "Set start frame",
    onclick = function(ev) 
      keep_dialog_size(get_start_frame)
    end
  }
  :button{
    id = "collapse_toggle",
    text = "Hide Options",
    onclick = function(ev) 
        toggle_options() 
    end
  }
  -----------------------------------------------------------------------
  -- OPTIONS --
  -----------------------------------------------------------------------
  :newrow()
  :canvas(option_label_canvas("option_layout_label", "Layout:"))
  :samerow()
  :radio{
    id="option_layout_horizontal",
    text="Horizontal",
    selected=not animation_vertical,
    onclick = function(ev)
        animation_vertical = false
        dlg:repaint()
    end
  }
  :radio{
    id="option_layout_vertical",
    text="Vertical",
    selected=animation_vertical,
    onclick = function(ev)
        animation_vertical = true
        dlg:repaint()
    end
  }
  :newrow()
  :canvas(option_label_canvas("option_animation_label", "Playback:"))
  :samerow()
  :check{
    id="option_animation_loop",
    text="Loop",
    selected=animation_loop,
    onclick = function(ev) 
        animation_loop = dlg.data["option_animation_loop"] 
    end
  }
  :check{
    id="option_animation_pingpong",
    text="Ping-Pong",
    selected=animation_pingpong,
    onclick = function(ev) 
        animation_pingpong = dlg.data["option_animation_pingpong"] 
        if not animation_pingpong then animation_order = 1 end -- Never keep playing in reverse
        update_mirror_flip_state()
    end
  }
  :check{
    id="option_animation_mirror_flip",
    text="Mirror-Flip", -- Only takes effect while Ping-Pong is enabled
    selected=animation_mirror_flip,
    onclick = function(ev) 
        animation_mirror_flip = dlg.data["option_animation_mirror_flip"] 
    end
  }
  :newrow()
  :canvas(option_label_canvas("option_frame_count_label", "Frames:"))
  :samerow()
  :number{
    id="option_frame_count",
    text=tostring(frame_count),
    onchange = function(ev)
      local value = math.floor(tonumber(dlg.data["option_frame_count"]) or frame_count_minimum)
      if value < frame_count_minimum then
        value = frame_count_minimum
        dlg:modify{ id="option_frame_count", text=tostring(value) }
      elseif value > frame_count_maximum then
        value = frame_count_maximum
        dlg:modify{ id="option_frame_count", text=tostring(value) }
      end
      if value ~= frame_count then
        frame_count = value
        update_helper_text()
        refresh_dialog_duration()
      end

      -- Keep the current frame inside the new range
      if frame_current > frame_count - 1 then
        frame_current = frame_count - 1
      end
      dlg:repaint()
    end
  }
  :newrow()
  :canvas(option_label_canvas("option_animation_fps_label", "FPS:"))
  :samerow()
  :slider{
    id="option_animation_fps",
    min=1, max=animation_fps_maximum, value=animation_fps,
    onchange = function(ev)
      set_fps(dlg.data["option_animation_fps"])
      update_dialog_duration_global()
    end
  }
  :samerow()
  :check{
    id="option_animation_fps_custom",
    text="Use Custom",
    selected=animation_fps_custom,
    hexpand=false,
    onclick = function(ev)
        animation_fps_custom = dlg.data["option_animation_fps_custom"]
        update_fps_custom_state()
        apply_frame_interval()
    end
  }
  :samerow()
  :button{
    id="option_frame_duration",
    text="...",
    hexpand=false,
    onclick = function(ev)
      toggle_dialog_duration()
    end
  }
  :newrow()
  :canvas(option_label_canvas("option_zoom_label", "Zoom:"))
  :samerow()
  :slider{
    id="option_zoom",
    min=1, max=100, value=zoom,
    onchange = function(ev)
      zoom = dlg.data["option_zoom"]
      dlg:repaint()
    end
  }


  create_dialog_duration()

  if options_is_collapsed then apply_options_visibility() end

  dlg:show{wait=false}

  if options_is_collapsed then keep_dialog_size(apply_options_visibility) end
  update_mirror_flip_state()
  update_fps_custom_state()

  -- Disable Play when the active document is closed
  listener = app.events:on('sitechange', function()
    if not sprite_is_open() then
      stop_animation()
      dlg:modify{ id="play", enabled=false }
    else
      dlg:modify{ id="play", enabled=true }
    end
    dlg:repaint()
  end)

  -- Keep the filename label in sync if the document is renamed (Save As)
  pcall(function()
    sprite_listener = spritesheet.events:on('filenamechange', update_document_name)
  end)
end

-- Checks if Aseprite document is open before running script
if not app.activeSprite then
  app.alert("No file found. Open an image in first!")
  return
end

-- Lock the Spritesheet Animation Player script to active Aseprite document
spritesheet = app.activeSprite

create_viewport()