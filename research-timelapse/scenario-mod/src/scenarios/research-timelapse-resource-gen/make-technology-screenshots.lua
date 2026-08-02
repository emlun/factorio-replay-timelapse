local OUTPUT_DIR = "research-timelapse"
local TECHNOLOGY_FILE_PATTERN = OUTPUT_DIR .. "/technology/%s-level-%d.png"
local PROGRESS_FILE_PATTERN = OUTPUT_DIR .. "/progress-bar/progress-%04d.png"
local PLATFORM_LOCATION_FILE_PATTERN = OUTPUT_DIR .. "/platform-location/%s.png"
local PLATFORM_CONNECTION_FILE_PATTERN = OUTPUT_DIR .. "/platform-connection/%s/%s.png"
local PLATFORM_PROGRESS_FILE_PATTERN = OUTPUT_DIR .. "/platform-progress/%dkm/%010d.png"
local MAX_LEVEL = 100
local MAX_SPACE_LENGTH = 100000


local function set_timeout (ticks, callback)
  local count = 0
  script.on_event(
    defines.events.on_tick,
    function (event)
      count = count + 1
      if count == ticks then
        script.on_event(defines.events.on_tick, nil)
        callback()
      end
    end
  )
end

local function event_handler_sequence(factory_seq)
  local current_handler = nil
  return function(event)
    if current_handler == nil and factory_seq[1] ~= nil then
      current_handler = factory_seq[1]()
    end
    if current_handler then
      if current_handler(event) then
        table.remove(factory_seq, 1)
        current_handler = nil
      end
    end
  end
end

local function research_prerequisites(force, tech)
  for prereq_name, prereq in pairs(tech.prerequisites) do
    research_prerequisites(force, prereq)
    force.technologies[prereq_name].researched = true
  end
end

local function record_technologies()
  game.print("Recording technologies...")

  local techs = prototypes.get_technology_filtered{{filter = "enabled"}}

  local force = game.players[1].force

  local tech_names = {}
  for name, tech in pairs(techs) do
    table.insert(tech_names, name)
  end

  force.research_queue = { tech_names[1] }
  local i = 0
  local screenshot_done = false

  return function (event)
    if event.tick % 8 == 0 then
      if force.current_research then
        game.take_screenshot{
          path = string.format(TECHNOLOGY_FILE_PATTERN, force.current_research.name, force.current_research.level),
          show_gui = true,
          force_render = true,
        }
        if (not force.current_research.research_unit_count_formula) or force.current_research.level >= MAX_LEVEL then
          table.remove(tech_names, i + 1)
        end
        screenshot_done = true
      end

    elseif event.tick % 8 == 4 then
      if force.current_research then
        if screenshot_done then
          force.research_progress = 1
          screenshot_done = false
        end
      else
        if #tech_names > 0 then
          while true do
            i = (i + 1) % #tech_names
            local next_tech_name = tech_names[i + 1]
            if not force.technologies[next_tech_name].researched then
              local has_prereqs = true
              for prereq_name, _ in pairs(prototypes.technology[next_tech_name].prerequisites) do
                if not force.technologies[prereq_name].researched then
                  has_prereqs = false
                  break
                end
              end
              if has_prereqs then
                force.research_queue = { next_tech_name }
                break
              end
            end
            if i == 0 then
              break
            end
          end
        else
          script.on_nth_tick(4, nil)
          game.print("Done recording technologies!")
          return true
        end
      end
    end
  end
end

local function record_progress()
  game.print("Recording research progress...")

  local last_p = -1
  local take_next_screenshot = false
  local force = game.players[1].force
  if force.current_research then
    force.research_progress = 0
  end
  research_prerequisites(force, force.technologies["automation"])
  force.technologies["automation"].researched = false
  force.research_queue = { "automation" }
  force.research_progress = 0

  local finished = false

  local function record(event)
    if finished then
      return true
    end

    if force.current_research then
      local p = math.floor(force.research_progress * 1000)
      if take_next_screenshot then
        game.take_screenshot {
          path = string.format(PROGRESS_FILE_PATTERN, p),
          show_gui = true,
          force_render = true,
        }
        take_next_screenshot = false
        last_p = p
      elseif p ~= last_p then
        take_next_screenshot = true
      else
        force.research_progress = math.min(1, force.research_progress + 0.0004)
      end
    end
  end

  script.on_event(
    defines.events.on_research_finished,
    function(event)
      set_timeout(
        25,
        function()
          game.take_screenshot {
            path = string.format(PROGRESS_FILE_PATTERN, 1000),
            show_gui = true,
            force_render = true,
          }
          game.print("Done recording progress!")
          script.on_nth_tick(4, nil)
          script.on_event(defines.events.on_tick, nil)
          script.on_event(defines.events.on_research_finished, nil)
          finished = true
        end
      )
    end
  )

  return record
end

local function get_or_create_platform()
  local player = game.players[1]
  local force = player.force

  if #force.platforms > 0 then
    return force.platforms[1]
  else
    force.research_all_technologies()
    local platform = force.create_space_platform {
      name = "Screenshooting star",
      planet = "nauvis",
      starter_pack = "space-platform-starter-pack",
    }
    platform.apply_starter_pack()
    player.enter_space_platform(platform)
    player.zoom = 1
    return platform
  end
end

local function record_space_locations()
  game.print("Recording space locations...")
  local player = game.players[1]

  local platform = get_or_create_platform()

  local space_locations = {}
  for _, loc in pairs(prototypes.space_location) do
    space_locations[#space_locations + 1] = loc
  end

  platform.space_location = space_locations[1]
  platform.paused = not platform.paused
  local count = 0

  return function(event)
    count = count + 1
    if count == 2 then
      game.take_screenshot {
        path = string.format(PLATFORM_LOCATION_FILE_PATTERN, platform.space_location.name),
        player = player,
        show_gui = true,
        force_render = true,
      }

    elseif count >= 3 then
      if #space_locations > 0 then
        platform.space_location = space_locations[1]
        platform.paused = not platform.paused
        table.remove(space_locations, 1)
        count = 0
      else
        return true
      end
    end
  end
end

local function record_space_connections()
  game.print("Recording space connections...")

  local player = game.players[1]
  local platform = get_or_create_platform()

  local space_connections = {}
  local space_connection_lengths_processed = {}
  for _, connection in pairs(prototypes.space_connection) do
    if connection.length <= MAX_SPACE_LENGTH then
      space_connections[#space_connections + 1] = connection
    end
  end

  local state = 0

  return function(event)
    state = state + 1

    if platform.space_connection then
      if state == -2 then
        game.take_screenshot {
          path = string.format(PLATFORM_CONNECTION_FILE_PATTERN, platform.space_connection.from.name, platform.space_connection.to.name),
          player = player,
          show_gui = true,
          force_render = true,
        }
        platform.distance = 0.1 / platform.space_connection.length

      elseif state >= 0 then
        local len = platform.space_connection.length
        local distance_km = state
        if distance_km < len and not space_connection_lengths_processed[len] then
          platform.distance = math.min(1, (distance_km + 1.1) / len)
          game.take_screenshot {
            path = string.format(PLATFORM_PROGRESS_FILE_PATTERN, len, distance_km),
            player = player,
            show_gui = true,
            force_render = true,
          }
        else
          platform.distance = 1
          space_connection_lengths_processed[len] = true
        end
      end

      if platform.distance >= 1 then
        platform.space_location = platform.space_connection.to
      end

    elseif #space_connections > 0 then
      local next_conn = space_connections[1]
      platform.space_connection = next_conn
      table.remove(space_connections, 1)
      state = -4

    else
      return true
    end
  end
end

return {
  run = function ()
    script.on_nth_tick(
      4,
      event_handler_sequence({
        record_technologies,
        record_progress,
        record_space_locations,
        -- record_space_connections,
        function ()
          return function (event)
            game.set_game_state {
              game_finished = true,
              player_won = true,
              can_continue = false,
            }
            return true
          end
        end
      })
    )
  end,
}
