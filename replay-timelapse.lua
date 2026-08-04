-- Output settings
local resolution = {x = 1920, y = 1080}  -- Output image resolution (1080p)
--local resolution = {x = 3840, y = 2160}  -- Output image resolution (4k)
local framerate = 60                     -- Timelapse frames per second
local speedup = 300                      -- Game seconds per timelapse second

local output_dir = "replay-timelapse"    -- Output directory (relative to Factorio script output directory)
local debug_enabled = false              -- Write debug info to <output_dir>/debug.log
local screenshot_filename_pattern = output_dir .. "/%d-%s/%010d.png"
local platform_ui_screenshot_filename_pattern = output_dir .. "/%d-%s-platform-ui/%010d.png"
local research_progress_filename = output_dir .. "/research-progress.csv"
local events_filename = output_dir .. "/events.csv"
local platform_progress_filename = output_dir .. "/platform-progress.csv"

-- Camera movement parameters
local min_zoom_planet = 0.03125 * 6      -- Min zoom level on planets (widest field of view)
local min_zoom_platform = 0.03125 * 6    -- Min zoom level on space platforms (widest field of view)
local max_zoom = 0.5                     -- Max zoom level (narrowest field of view)
local margin_fraction = 0.05             -- Fraction of screen to leave as margin on each edge
local shrink_threshold = 0.75            -- Shrink base boundary when base width or height is less than this fraction of it
local shrink_delay_s = 3                 -- Seconds to wait since last boundary expansion before shrinking base boundary
local shrink_time_s = 2                  -- Seconds to complete a boundary shrink
local shrink_abort_transition_s = 0.5    -- Seconds of smooth transition after aborting a shrink
local recently_built_seconds = 2         -- When at minimum zoom, track buildings built in the last this many seconds
local platform_idle_delay_s = 10         -- Seconds to wait since last activity before returning to front of space platforms
local base_bbox_lerp_step = 0.35         -- Exponential approach factor for base boundary tracking
local camera_lerp_step = 0.35            -- Exponential approach factor for camera movement
local camera_idle_lerp_step = 0.01       -- Exponential approach factor for camera movement when returning to front of space platforms
local shrink_timeout_seconds = 30        -- Stop shrinking forever after base has been too large for camera for this many timelapse seconds (saves a lot of performance for large bases)


-- Game constants
local tick_per_s = 60
local tile_size_px = 32
local min_zoom_hard = 0.03125            -- Minimum zoom allowed by the game
local platform_front_range = prototypes.entity['railgun-turret'].attack_parameters.range + 2

-- Derived parameters
local resolution_correction = math.max(resolution.x / 1920, resolution.y / 1080)
min_zoom_planet = math.max(min_zoom_hard, min_zoom_planet * resolution_correction)
min_zoom_platform = math.max(min_zoom_hard, min_zoom_platform * resolution_correction)
max_zoom = max_zoom * resolution_correction
local nth_tick = tick_per_s * speedup / framerate
local recently_built_ticks = recently_built_seconds * tick_per_s * speedup
local margin_expansion_factor = 1 + (2 * margin_fraction)
local shrink_delay_ticks = shrink_delay_s * tick_per_s * speedup
local shrink_time_ticks = shrink_time_s * tick_per_s * speedup
local shrink_abort_recovery_ticks = shrink_abort_transition_s * tick_per_s * speedup
local shrink_timeout_frames = shrink_timeout_seconds * framerate
local idle_delay_ticks = platform_idle_delay_s * tick_per_s * speedup


local function adjust_lerp_step_from_30fps_to_60fps(lerp_step)
  return 1 - math.sqrt(1 - lerp_step)
end

local function debug_write(...)
  if debug_enabled then
    helpers.write_file(output_dir .. "/debug.log", string.format(...), true)
  end
end

local function debug_println(fmt, ...)
  debug_write(fmt .. "\n", ...)
end

if framerate == 60 then
  base_bbox_lerp_step = adjust_lerp_step_from_30fps_to_60fps(base_bbox_lerp_step)
  camera_lerp_step = adjust_lerp_step_from_30fps_to_60fps(camera_lerp_step)
  camera_idle_lerp_step = adjust_lerp_step_from_30fps_to_60fps(camera_idle_lerp_step)
end


-- Return the bounding box of an entity.
local function entity_bbox(entity)
  return {
    l = entity.bounding_box.left_top.x,
    r = entity.bounding_box.right_bottom.x,
    t = entity.bounding_box.left_top.y,
    b = entity.bounding_box.right_bottom.y,
  }
end

-- Compute the smallest bounding box containing the union of two bounding boxes.
local function expand_bbox(bbox_a, bbox_b)
  return {
    l = math.floor(math.min(bbox_a.l, bbox_b.l or bbox_a.l)),
    r = math.ceil(math.max(bbox_a.r, bbox_b.r or bbox_a.r)),
    t = math.floor(math.min(bbox_a.t, bbox_b.t or bbox_a.t)),
    b = math.ceil(math.max(bbox_a.b, bbox_b.b or bbox_a.b)),
  }
end

-- Linearly interpolate between two bounding boxes.
-- t: Interpolation parameter in the interval [0, 1]
local function lerp_bbox(bbox_a, bbox_b, t)
  local s = 1 - t
  return {
    l = s * bbox_a.l + t * bbox_b.l,
    r = s * bbox_a.r + t * bbox_b.r,
    t = s * bbox_a.t + t * bbox_b.t,
    b = s * bbox_a.b + t * bbox_b.b,
  }
end

-- Linearly interpolate only the x axis between two bounding boxes.
-- t: Interpolation parameter in the interval [0, 1]
local function lerp_bbox_x(bbox_a, bbox_b, t)
  local s = 1 - t
  return {
    l = s * bbox_a.l + t * bbox_b.l,
    r = s * bbox_a.r + t * bbox_b.r,
    t = bbox_a.t,
    b = bbox_a.b,
  }
end

-- Linearly interpolate only the y axis between two bounding boxes.
-- t: Interpolation parameter in the interval [0, 1]
local function lerp_bbox_y(bbox_a, bbox_b, t)
  local s = 1 - t
  return {
    l = bbox_a.l,
    r = bbox_a.r,
    t = s * bbox_a.t + t * bbox_b.t,
    b = s * bbox_a.b + t * bbox_b.b,
  }
end

-- Linear interpolation between two numbers
-- t: Interpolation parameter in the interval [0, 1]
local function lerp(a, b, t)
  return (1 - t) * a + t * b
end

-- Sinusoidal interpolation between 0 and 1
-- t: Interpolation parameter in the interval [0, 1]
local function sirp(t)
  return (math.sin((t - 0.5) * math.pi) + 1) / 2
end


-- Ease-in interpolation between 0 and 1
-- t: Interpolation parameter in the interval [0, 1]
-- f: Interpolation point where easing ends
local function ease_in(t, f)
  local alpha = 1 / (1 + math.pi/2 * (1/f - 1))

  if t <= f then
      return alpha * (1 - math.cos(t / (f / (math.pi/2))))
  else
    return (1 - alpha) / (1 - f) * (t - f) + alpha;
  end
end


-- Ease-out interpolation between 0 and 1
-- t: Interpolation parameter in the interval [0, 1]
-- f: Interpolation point from end where easing ends
local function ease_out(t, f)
  return 1 - ease_in(1 - t, f)
end


-- Ease-in-out interpolation between 0 and 1
-- t: Interpolation parameter in the interval [0, 1]
-- f: Interpolation point from start and end where easing ends
local function ease_in_out(t, f)
  if t < 0.5 then
    return ease_in(t * 2, f * 2) / 2
  else
    return ease_out((t - 0.5) * 2, f * 2) / 2 + 0.5
  end
end


-- Clamp number within a range
-- t: Number to clamp
-- t_min: Minimum value for t
-- t_max: Maximum value for t
local function clamp(t, t_min, t_max)
  return math.max(t_min, math.min(t_max, t))
end

-- Linear interpolation between two cameras
-- t: Interpolation factor in the interval [0, 1]
-- Position and zoom are interpolated, desired zoom is taken from camera_b.
local function lerp_camera(camera_a, camera_b, t)
  local s = 1 - t
  return {
    position = {
      x = s * camera_a.position.x + t * camera_b.position.x,
      y = s * camera_a.position.y + t * camera_b.position.y,
    },
    zoom = s * camera_a.zoom + t * camera_b.zoom,
    desired_zoom = camera_b.desired_zoom,
  }
end

-- Compute the smallest bounding box covering all of the player's buildings.
-- surface_index: index of the surface to traverse
local function base_bbox(surface_index)
  local entities = game.surfaces[surface_index].find_entities_filtered{force = "player"}
  local result = {}
  for _, entity in ipairs(entities) do
    if not (
          entity.type == 'artillery-flare'
          or entity.type == 'artillery-projectile'
          or entity.type == 'beam'
          or entity.type == 'car'
          or entity.type == 'character'
          or entity.type == 'corpse'
          or entity.type == 'explosion'
          or entity.type == 'fire'
          or entity.type == 'particle-source'
          or entity.type == 'projectile'
          or entity.type == 'rocket-silo-rocket'
          or entity.type == 'rocket-silo-rocket-shadow'
          or entity.type == 'stream'
          or entity.name == 'crash-site-spaceship'
          or entity.name == 'cargo-pod'
          or entity.name == 'fulgoran-ruin-attractor'
        ) then
      result = expand_bbox(entity_bbox(entity), result)
    end
  end
  return result
end

-- Compute the center of a bounding box.
local function bbox_center(bbox)
  return { x = (bbox.l + bbox.r) / 2, y = (bbox.t + bbox.b) / 2 }
end

-- Compute the squared Euclidean distance of two positions.
local function sqdist(pos_a, pos_b)
  local dx = pos_a.x - pos_b.x
  local dy = pos_a.y - pos_b.y
  return math.sqrt(dx^2 + dy^2)
end

-- Compute a camera view centered on and zoomed out (as far as allowed) to cover a bounding box.
local function compute_camera(bbox, min_zoom)
  local center = bbox_center(bbox)

  local w_tile = bbox.r - bbox.l
  local h_tile = bbox.b - bbox.t

  local w_px = w_tile * tile_size_px * margin_expansion_factor
  local h_px = h_tile * tile_size_px * margin_expansion_factor

  local desired_zoom = math.min(1, resolution.x / w_px, resolution.y / h_px)
  local zoom = math.min(max_zoom, math.max(min_zoom, desired_zoom))

  return {
    position = center,
    zoom = zoom,
    desired_zoom = desired_zoom,
  }
end

-- Compute a new camera with the same settings but a different position.
local function move_camera(camera, xy)
  return {
    position = xy,
    zoom = camera.zoom,
    desired_zoom = camera.desired_zoom,
  }
end

-- Compute a new camera with the same settings but a displaced position.
local function translate_camera(camera, dxy)
  return move_camera(camera, {
    x = camera.position.x + dxy.x,
    y = camera.position.y + dxy.y,
  })
end

-- Compute the bounding box for a camera's view, excluding the margins.
local function camera_bbox(camera)
  local f = 2 * camera.zoom * tile_size_px * margin_expansion_factor
  return {
    l = camera.position.x - resolution.x / f,
    r = camera.position.x + resolution.x / f,
    t = camera.position.y - resolution.y / f,
    b = camera.position.y + resolution.y / f,
  }
end

-- If the camera is larger than the bounding box, move the camera as little as
-- possible to cover the bounding box.
-- If the camera is smaller than the bounding box, move the camera as little as
-- possible to be within the bounding box.
-- This applies to each dimension independently.
local function pan_camera_to_cover_bbox(camera, bbox)
  if bbox.l ~= nil then
    local cbb = camera_bbox(camera)
    local bbox_w = bbox.r - bbox.l
    local bbox_h = bbox.b - bbox.t
    local camera_w = cbb.r - cbb.l
    local camera_h = cbb.b - cbb.t

    if camera_w < bbox_w then
      if cbb.l < bbox.l then
        camera = translate_camera(camera, { x = bbox.l - cbb.l, y = 0 })
      elseif cbb.r > bbox.r then
        camera = translate_camera(camera, { x = bbox.r - cbb.r, y = 0 })
      end
    else
      if bbox.l < cbb.l then
        camera = translate_camera(camera, { x = bbox.l - cbb.l, y = 0 })
      elseif bbox.r > cbb.r then
        camera = translate_camera(camera, { x = bbox.r - cbb.r, y = 0 })
      end
    end

    if camera_h < bbox_h then
      if cbb.t < bbox.t then
        camera = translate_camera(camera, { x = 0, y = bbox.t - cbb.t })
      elseif cbb.b > bbox.b then
        camera = translate_camera(camera, { x = 0, y = bbox.b - cbb.b })
      end
    else
      if bbox.t < cbb.t then
        camera = translate_camera(camera, { x = 0, y = bbox.t - cbb.t })
      elseif bbox.b > cbb.b then
        camera = translate_camera(camera, { x = 0, y = bbox.b - cbb.b })
      end
    end
  end

  return camera
end

-- Compute an ffmpeg time duration expressing the given frame count.
local function frame_to_timestamp(frame)
  local s = math.floor(frame / framerate)
  local m = math.floor(s / 60)
  local h = math.floor(m / 60)
  local f = frame % framerate
  return string.format("%02d:%02d:%02d:%02d", h, m % 60, s % 60, f)
end

-- Map the function `f` over the elements of `elems`.
local function map(elems, f)
  local result = {}
  for k, v in pairs(elems) do
    result[k] = f(v)
  end
  return result
end

-- Retain the elements of `arr` for which `pred` returns truthy.
local function filter(arr, pred)
  local result = {}
  for k, v in pairs(arr) do
    if pred(v, k) then
      table.insert(result, v)
    end
  end
  return result
end

-- Write CSV headers to the research progress files.
local function init_research_csv()
  helpers.write_file(
    events_filename,
    string.format("%s,%s,%s,%s,%s\n", "tick", "frame", "timestamp", "event", "...info"),
    false
  )
  helpers.write_file(
    research_progress_filename,
    string.format("%s,%s,%s,%s,%s,%s\n", "state", "tick", "frame", "timestamp", "research_name", "research_progress"),
    false
  )
  helpers.write_file(
    platform_progress_filename,
    string.format("%s,%s,%s,%s,%s,%s,%s,%s,%s\n", "tick", "frame", "timestamp", "surface_index", "surface_name", "location", "last_visited", "from", "to", "distance"),
    false
  )
end

local function setup_surface(surface_index)
  local min_zoom = game.surfaces[surface_index].planet and min_zoom_planet or min_zoom_platform
  local bbox = { l = -30, r = 30, t = -30, b = 30 }
  local current_camera = compute_camera(bbox, min_zoom)
  local last_activity = 0
  local last_activity_top_and_mid = nil
  local last_expansion = 0
  local last_expansion_bbox = bbox
  local recently_built_bboxes = {}
  local shrink_start_tick = nil
  local shrink_start_camera = nil
  local shrink_abort_tick = nil
  local shrink_abort_camera = nil
  local stop_shrinking_counter = 0

  for i = 1, recently_built_ticks do
    recently_built_bboxes[i] = {}
  end

  local function watch(frame_num)
    local filename_pattern = screenshot_filename_pattern
    local surface = game.surfaces[surface_index]

    game.take_screenshot{
      surface = surface,
      position = current_camera.position,
      resolution = {resolution.x, resolution.y},
      zoom = current_camera.zoom,
      path = string.format(filename_pattern, surface_index, surface.name, frame_num),
      show_entity_info = true,
      daytime = 0,
      hide_clouds = true,
      hide_fog = true,
      allow_in_replay = true,
      anti_alias = true,
      force_render = true,
    }
  end

  local function compute_recently_built_camera(event)
    if game.surfaces[surface_index].platform ~= nil and (event.tick - last_activity) >= idle_delay_ticks then
      if last_activity_top_and_mid == nil then
        local base_bb = base_bbox(surface_index)
        last_activity_top_and_mid = { t = base_bb.t, mid = (base_bb.l + base_bb.r) / 2 }
      end

      local current_camera_bbox = camera_bbox(current_camera)
      local camera_h = current_camera_bbox.b - current_camera_bbox.t
      local idle_focus = {
        x = last_activity_top_and_mid.mid,
        y = last_activity_top_and_mid.t - platform_front_range + (camera_h / 2),
      }
      return lerp_camera(
        current_camera,
        { position = idle_focus, zoom = min_zoom, desired_zoom = min_zoom },
        camera_idle_lerp_step
      )

    else
      local recent_bboxes = filter(recently_built_bboxes, function(bbox) return bbox.l ~= nil end)
      table.sort(
        recent_bboxes,
        function(pos_a, pos_b)
          return sqdist(bbox_center(pos_a), current_camera.position) < sqdist(bbox_center(pos_b), current_camera.position)
        end
      )

      local cbb = camera_bbox(current_camera)
      local camera_w = cbb.r - cbb.l
      local camera_h = cbb.b - cbb.t
      local recent_bbox = {}
      for _, rbbox in ipairs(recent_bboxes) do
        if recent_bbox.l == nil then
          recent_bbox = rbbox
        else
          local expanded_bbox = expand_bbox(rbbox, recent_bbox)
          local ebbox_w = expanded_bbox.r - expanded_bbox.l
          local ebbox_h = expanded_bbox.b - expanded_bbox.t
          if ebbox_w < camera_w or ebbox_h < camera_h then
            recent_bbox = expanded_bbox
          end
        end
      end

      return pan_camera_to_cover_bbox(
        {
          position = current_camera.position,
          zoom = min_zoom,
          desired_zoom = min_zoom,
        },
        recent_bbox
      )
    end
  end

  local function watch_base(event, frame_num)
    local target_camera = current_camera

    if game.surfaces[surface_index].platform then
      local plat = game.surfaces[surface_index].platform

      game.take_screenshot{
        surface = surface,
        position = current_camera.position,
        resolution = {resolution.x, resolution.y},
        zoom = current_camera.zoom,
        path = string.format(platform_ui_screenshot_filename_pattern, surface_index, surface.name, frame_num),
        show_gui = true,
        show_entity_info = true,
        daytime = 0,
        hide_clouds = true,
        hide_fog = true,
        allow_in_replay = true,
        anti_alias = true,
        force_render = true,
      }

      if plat.space_location then
        helpers.write_file(
          platform_progress_filename,
          string.format(
            "%d,%d,%s,%d,%s,%s,%s,%s,%s,%s\n",
            event.tick,
            frame_num,
            frame_to_timestamp(frame_num),
            surface_index,
            game.surfaces[surface_index].name,
            plat.space_location.name,
            "",
            "",
            "",
            ""
          ),
          true
        )
      end
      if plat.space_connection then
        helpers.write_file(
          platform_progress_filename,
          string.format(
            "%d,%d,%s,%d,%s,%s,%s,%s,%s,%s\n",
            event.tick,
            frame_num,
            frame_to_timestamp(frame_num),
            surface_index,
            game.surfaces[surface_index].name,
            "",
            (plat.last_visited_space_location or {}).name,
            plat.space_connection.from.name,
            plat.space_connection.to.name,
            plat.distance
          ),
          true
        )
      end
    end

    if stop_shrinking_counter < shrink_timeout_frames then
      local base_bb = base_bbox(surface_index)
      local expanded_bbox = expand_bbox(bbox, base_bb)
      if (expanded_bbox.l < last_expansion_bbox.l)
        or (expanded_bbox.r > last_expansion_bbox.r)
        or (expanded_bbox.t < last_expansion_bbox.t)
        or (expanded_bbox.b > last_expansion_bbox.b)
      then
        last_expansion = event.tick
        last_expansion_bbox = expanded_bbox
      end

      if base_bb.l ~= nil and shrink_start_tick ~= nil and shrink_abort_tick == nil then
        local current_camera_bbox = camera_bbox(current_camera)
        if (base_bb.l < current_camera_bbox.l)
          or (base_bb.r > current_camera_bbox.r)
          or (base_bb.t < current_camera_bbox.t)
          or (base_bb.b > current_camera_bbox.b)
        then
          shrink_abort_tick = event.tick
          shrink_abort_camera = current_camera
        end
      end

      if base_bb.l ~= nil and shrink_start_tick == nil and (event.tick - last_expansion) >= shrink_delay_ticks then
        local target_bbox = bbox
        local shrinking = false
        if (base_bb.r - base_bb.l) / (bbox.r - bbox.l) < shrink_threshold then
          target_bbox = lerp_bbox_x(target_bbox, base_bb, 1)
          shrinking = true
        end
        if (base_bb.b - base_bb.t) / (bbox.b - bbox.t) < shrink_threshold then
          target_bbox = lerp_bbox_y(target_bbox, base_bb, 1)
          shrinking = true
        end

        if shrinking then
          shrink_start_tick = event.tick
          shrink_start_camera = current_camera
          shrink_abort_tick = nil
          shrink_abort_camera = nil
          bbox = base_bb
          last_expansion = event.tick
          last_expansion_bbox = bbox
        end
      else
        bbox = lerp_bbox(bbox, expanded_bbox, base_bbox_lerp_step)
      end

      local bbox_target_camera = compute_camera(bbox, min_zoom)
      if bbox_target_camera.desired_zoom < min_zoom then
        stop_shrinking_counter = stop_shrinking_counter + 1
        bbox_target_camera = compute_recently_built_camera(event)
      else
        stop_shrinking_counter = 0
      end

      local shrink_target_camera = nil
      if shrink_start_tick ~= nil then
        local shrink_tick = event.tick - shrink_start_tick
        if (shrink_abort_tick == nil and shrink_tick > shrink_time_ticks)
          or (shrink_abort_tick ~= nil and event.tick - shrink_abort_tick >= shrink_abort_recovery_ticks)
        then
          shrink_start_tick = nil
          shrink_start_camera = nil
          shrink_abort_tick = nil
          shrink_abort_camera = nil
        else
          shrink_target_camera = lerp_camera(
            shrink_start_camera,
            bbox_target_camera,
            sirp(shrink_tick / shrink_time_ticks)
          )
        end
      end

      target_camera = bbox_target_camera
      if shrink_abort_tick ~= nil and shrink_abort_camera ~= nil then
        target_camera = lerp_camera(
          shrink_abort_camera,
          bbox_target_camera,
          (event.tick - shrink_abort_tick) / shrink_abort_recovery_ticks
        )
      elseif shrink_target_camera ~= nil then
        target_camera = shrink_target_camera
      end

    else
      target_camera = compute_recently_built_camera(event)
    end

    current_camera = lerp_camera(current_camera, target_camera, camera_lerp_step)

    watch(frame_num)

    for i = 1, speedup  do
      local idx = ((event.tick + i) % recently_built_ticks) + 1
      recently_built_bboxes[idx] = {}
    end
  end

  local function on_built_entity(event)
    local idx = (event.tick % recently_built_ticks) + 1
    recently_built_bboxes[idx] = expand_bbox(entity_bbox(event.entity), recently_built_bboxes[idx] or {})
    last_activity = event.tick
  end

  return {
    watch_base = watch_base,
    on_built_entity = on_built_entity,
  }
end

local function run()
  local surfaces = {}
  local frame_num = 0
  local all_built_entity_types = {}
  local all_built_entity_names = {}

  local function record_research(tick, frame_num)
    local force = game.players[1].force
    if force.current_research then
      local research = force.current_research
      helpers.write_file(
        research_progress_filename,
        string.format(
          "current,%s,%s,%s,%s,%s\n",
          tick,
          frame_num,
          frame_to_timestamp(frame_num),
          research.name,
          force.research_progress
        ),
        true
      )
    else
      helpers.write_file(
        research_progress_filename,
        string.format(
          "none,%s,%s,%s,,\n",
          tick,
          frame_num,
          frame_to_timestamp(frame_num)
        ),
        true
      )
    end
  end

  local function get_surface(surface_index)
    if surfaces[surface_index] == nil then
      surfaces[surface_index] = setup_surface(surface_index)
    end
    return surfaces[surface_index]
  end

  init_research_csv()

  script.on_nth_tick(
    nth_tick,
    function(event)
      record_research(event.tick, frame_num)

      for _, surface in pairs(game.surfaces) do
        local si = surface.index
        get_surface(si).watch_base(event, frame_num)
      end

      frame_num = frame_num + 1
    end
  )

  script.on_event(
    defines.events.on_research_finished,
    function (event)
      helpers.write_file(
        events_filename,
        string.format(
          "%s,%s,%s,%s,%s,",
          event.tick,
          frame_num,
          frame_to_timestamp(frame_num),
          "research-finished",
          event.research.name
        ),
        true
      )
      helpers.write_file(events_filename, event.research.localised_name, true)
      helpers.write_file(events_filename, "\n", true)
    end
  )

  script.on_event(
    defines.events.on_built_entity,
    function (event)
      get_surface(event.entity.surface_index).on_built_entity(event)

      if debug_enabled then
        if not all_built_entity_types[event.entity.type] then
          all_built_entity_types[event.entity.type] = true
          debug_println("on_built_entity type: %s %d %s", event.entity.type, event.entity.surface_index,
            game.surfaces[event.entity.surface_index].name)
        end
        if not all_built_entity_names[event.entity.name] then
          all_built_entity_names[event.entity.name] = true
          debug_println("on_built_entity name: %s %d %s", event.entity.name, event.entity.surface_index,
            game.surfaces[event.entity.surface_index].name)
        end
      end
    end
  )

  script.on_event(
    defines.events.on_rocket_launch_ordered,
    function (event)
      helpers.write_file(
        events_filename,
        string.format(
          "%s,%s,%s,%s,%s\n",
          event.tick,
          frame_num,
          frame_to_timestamp(frame_num),
          "rocket-launch-ordered",
          event.rocket_silo.surface_index
        ),
        true
      )
    end
  )

  script.on_event(
    defines.events.on_space_platform_changed_state,
    function (event)
      if event.platform.space_location then
        helpers.write_file(
          events_filename,
          string.format(
            "%s,%s,%s,%s,%s\n",
            event.tick,
            frame_num,
            frame_to_timestamp(frame_num),
            "space-platform-location",
            event.platform.space_location.name
          ),
          true
        )
      end
      if event.platform.space_connection then
        helpers.write_file(
          events_filename,
          string.format(
            "%s,%s,%s,%s,%s\n",
            event.tick,
            frame_num,
            frame_to_timestamp(frame_num),
            "space-platform-destination",
            event.platform.space_connection.to.name
          ),
          true
        )
      end
    end
  )

  script.on_event(
    defines.events.on_surface_created,
    function (event)
      local platform = game.surfaces[event.surface_index].platform
      if platform then
        helpers.write_file(
          events_filename,
          string.format(
            "%s,%s,%s,%s,%s,%s\n",
            event.tick,
            frame_num,
            frame_to_timestamp(frame_num),
            "space-platform-created",
            platform.name,
            platform.space_location.name
          ),
          true
        )
      end
    end
  )
end

return {
  run = run,
}
