for name, tech in pairs(data.raw['technology']) do
  if tech.research_trigger ~= nil then
    tech.unit = {
      count = 100,
      time = 60,
      ingredients = { {"automation-science-pack", 1} }
    }
    tech.research_trigger = nil
  end
end

for _, typ in pairs({ "planet", "space-location" }) do
  for name, prot in pairs(data.raw[typ]) do
    prot.gravity_pull = 0
  end
end

for _, typ in pairs({ "planet", "space-location", "space-connection" }) do
  for name, prot in pairs(data.raw[typ]) do
    prot.asteroid_spawn_definitions = nil
  end
end
