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
