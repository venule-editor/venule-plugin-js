-- What the commands of venule-js do. Each function in `js` belongs to an entry in plugin.toml.
local js = {}

local bin = "node_modules/.bin/"

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
local function count(n, one) return n .. " " .. one .. (n == 1 and "" or "s") end
local function add(list, x) list[#list + 1] = x end
local function lines(s) return ((s or ""):gsub("\r\n", "\n") .. "\n"):gmatch("(.-)\n") end
local function folder(path) return path:match("^(.*)/[^/]*$") or "" end
local function under(dir, name) return dir == "" and name or dir .. "/" .. name end

-- The nearest of `names` from the folder of `path` up to the project's: its folder and its name.
local function nearest(path, names)
  if path:sub(1, 1) == "/" then return end
  local dir = folder(path)
  while true do
    for _, name in ipairs(names) do if ven.exists(under(dir, name)) then return dir, name end end
    if dir == "" then return end
    dir = folder(dir)
  end
end

-- The tools count UTF-16 units, Venule counts bytes. `texts` keeps the rows of the files.
local function byte_col(texts, path, row, col)
  if not col then return end
  if not texts[path] then
    local rows = {}
    for line in lines(ven.read(path)) do add(rows, line) end
    texts[path] = rows
  end
  local line = texts[path][row]
  if not line or not line:find("[\128-\255]") then return col end
  local at, left = 1, col - 1
  while left > 0 and at <= #line do
    local b = line:byte(at)
    local size = b < 128 and 1 or b < 224 and 2 or b < 240 and 3 or 4
    at, left = at + size, left - (size == 4 and 2 or 1)
  end
  return at
end

-- One check at a time for each kind. A new one ends the one before.
local going = {}

local function check(kind, command, done)
  if going[kind] then ven.stop(going[kind]) end
  ven.say("Checking…")
  command.beside = true
  local mine
  mine = ven.run(command, function(result)
    if going[kind] ~= mine then return end
    going[kind] = nil
    if result.code == -1 then return ven.say(trim(result.err) ~= "" and trim(result.err):match("^[^\n]*") or "The check was stopped", "bad") end
    done(result)
  end)
  going[kind] = mine
end

local function report(source, problems)
  ven.problems(source, problems)
  if #problems == 0 then return ven.say("No problems", "good") end
  local errors = 0
  for _, p in ipairs(problems) do if p.level == "error" then errors = errors + 1 end end
  local what = {}
  if errors > 0 then add(what, count(errors, "error")) end
  if #problems > errors then add(what, count(#problems - errors, "warning")) end
  ven.say(table.concat(what, " and ") .. ". Space d lists them", errors > 0 and "bad" or nil)
end

local function broken(title, result)
  ven.panel(title, trim(result.out .. "\n" .. result.err))
  ven.say(title .. " did not work", "bad")
end

-- Linters ----------------------------------------------------------------------

local linters = {
  eslint = { title = "ESLint", check = { "--format", "json", "." }, fix = { "--fix" } },
  biome = { title = "Biome", check = { "lint", "--reporter=github", "--max-diagnostics=500" }, fix = { "lint", "--write" } },
  oxlint = { title = "Oxlint", check = { "--format=github" }, fix = { "--fix" } },
}

local function linter()
  local want = ven.setting("linter")
  if linters[want] then
    if ven.exists(bin .. want) then return want end
    return nil, "There is no " .. linters[want].title .. " in this project"
  end
  -- Biome may be there only to format, so its settings have to be there too.
  if ven.exists(bin .. "biome") and (ven.exists("biome.json") or ven.exists("biome.jsonc")) then return "biome" end
  for _, name in ipairs({ "eslint", "oxlint", "biome" }) do if ven.exists(bin .. name) then return name end end
  return nil, "There is no ESLint, Biome or Oxlint in this project"
end

local function with(name, args, more)
  local command = { bin .. name }
  for _, a in ipairs(args) do add(command, a) end
  add(command, more)
  return command
end

local function from_eslint(out)
  local list = ven.json(out:match("%[.*%]") or "")
  if not list then return end
  local problems, texts = {}, {}
  for _, f in ipairs(list) do
    for _, m in ipairs(f.messages or {}) do
      local row = m.line or 1
      local to = m.endLine == row and m.endColumn or nil
      add(problems, {
        path = f.filePath, row = row, col = byte_col(texts, f.filePath, row, m.column), end_col = byte_col(texts, f.filePath, row, to),
        message = m.message .. (m.ruleId and " (" .. m.ruleId .. ")" or ""), level = m.severity == 2 and "error" or "warning",
      })
    end
  end
  return problems
end

-- `::error file=a.js,line=1,col=2,title=rule::message`, as for GitHub's own checks.
local function from_github(out)
  local problems, texts = {}, {}
  for line in lines(out) do
    local level, rest, message = line:match("^::(%a+) (.-)::(.*)$")
    if level then
      local at = {}
      for key, value in rest:gmatch("(%w+)=([^,]*)") do at[key] = value:gsub("%%2C", ","):gsub("%%3A", ":") end
      local row, last = tonumber(at.line) or 1, tonumber(at.endLine)
      if at.file then
        local to = (not last or last == row) and tonumber(at.endColumn) or nil
        message = message:gsub("%%0A", "\n"):gsub("%%0D", ""):gsub("%%25", "%%")
        add(problems, {
          path = at.file, row = row, col = byte_col(texts, at.file, row, tonumber(at.col)), end_col = byte_col(texts, at.file, row, to),
          message = message .. (at.title and " (" .. at.title .. ")" or ""), level = level == "error" and "error" or level == "warning" and "warning" or "hint",
        })
      end
    end
  end
  return problems
end

function js.check()
  local name, why = linter()
  if not name then return ven.say(why, "bad") end
  check("lint", with(name, linters[name].check), function(result)
    local problems
    if name == "eslint" then problems = from_eslint(result.out) else problems = from_github(result.out) end
    if not problems or (#problems == 0 and result.code ~= 0) then return broken(linters[name].title, result) end
    report("lint", problems)
  end)
end

function js.fix(file)
  local name, why = linter()
  if not name then return ven.say(why, "bad") end
  if ven.read(file.path) ~= file:text() then return ven.say("Save the file first. " .. linters[name].title .. " changes it on the disk", "bad") end
  ven.run(with(name, linters[name].fix, file.path), function(result)
    -- 1 means that there are problems left.
    if result.code ~= 0 and result.code ~= 1 then return broken(linters[name].title, result) end
    ven.say(result.code == 0 and linters[name].title .. " has nothing more to fix" or "Fixed what " .. linters[name].title .. " can fix. Space a k shows the rest", result.code == 0 and "good" or nil)
  end)
end

-- Types ------------------------------------------------------------------------

function js.types(file)
  local tool = ven.exists(bin .. "vue-tsc") and "vue-tsc" or ven.exists(bin .. "tsc") and "tsc"
  if not tool then return ven.say("There is no TypeScript in this project", "bad") end
  local dir, name = nearest(file.path, { "tsconfig.json", "jsconfig.json" })
  if not dir then return ven.say("There is no tsconfig.json for this file", "bad") end
  local config = under(dir, name)
  -- One that only names others checks nothing by itself.
  local build = (ven.read(config) or ""):find('"references"%s*:')
  local command = build and { bin .. tool, "-b", config, "--noEmit", "--pretty", "false" } or { bin .. tool, "--noEmit", "--pretty", "false", "-p", config }
  check("types", command, function(result)
    local problems, texts = {}, {}
    for line in lines(result.out) do
      local path, row, col, level, code, message = line:match("^(.-)%((%d+),(%d+)%): (%a+) (TS%d+): (.*)$")
      if path then
        row = tonumber(row)
        add(problems, { path = path, row = row, col = byte_col(texts, path, row, tonumber(col)), message = message .. " (" .. code .. ")", level = level == "error" and "error" or "warning" })
      elseif #problems > 0 and line:match("^%s+%S") then
        problems[#problems].message = problems[#problems].message .. "\n" .. trim(line)
      end
    end
    if #problems == 0 and result.code ~= 0 then return broken("The check", result) end
    report("types", problems)
  end)
end

-- Scripts ----------------------------------------------------------------------

local managers = { { "pnpm", "pnpm-lock.yaml", "--dir" }, { "yarn", "yarn.lock", "--cwd" }, { "bun", "bun.lock", "--cwd" }, { "bun", "bun.lockb", "--cwd" }, { "npm", "package-lock.json", "--prefix" } }

local function manager(package)
  local want = ven.setting("manager")
  for _, m in ipairs(managers) do if m[1] == want then return m end end
  -- package.json can say it as well: "packageManager": "pnpm@9.1.0".
  local said = type(package.packageManager) == "string" and package.packageManager:match("^%a+")
  for _, m in ipairs(managers) do if m[1] == said then return m end end
  for _, m in ipairs(managers) do if ven.exists(m[2]) then return m end end
  return managers[#managers]
end

-- Splits what you type like a shell does: at spaces, except in quotes.
local function words(s)
  local out, at = {}, 1
  while true do
    at = s:find("%S", at)
    if not at then return out end
    local word = ""
    while at <= #s and not s:sub(at, at):match("%s") do
      local c = s:sub(at, at)
      local stop = (c == "'" or c == '"') and s:find(c, at + 1, true)
      if stop then word, at = word .. s:sub(at + 1, stop - 1), stop + 1 else word, at = word .. c, at + 1 end
    end
    add(out, word)
  end
end

function js.scripts(file)
  local dir = nearest(file.path, { "package.json" })
  if not dir then return ven.say("There is no package.json for this file", "bad") end
  local package = ven.json(ven.read(under(dir, "package.json")) or "")
  if type(package) ~= "table" then return ven.say(under(dir, "package.json") .. " is not valid JSON", "bad") end
  local tool = manager(ven.json(ven.read("package.json") or "") or package)
  local items = {}
  for name, what in pairs(type(package.scripts) == "table" and package.scripts or {}) do
    if type(what) == "string" then add(items, { title = "run " .. name, note = what }) end
  end
  table.sort(items, function(a, b) return a.title < b.title end)
  add(items, { title = "install", note = "get the packages that package.json names" })
  add(items, { title = tool[1] == "npm" and "install --save-dev" or "add -D", note = "add a package for development" })
  add(items, { title = tool[1] == "npm" and "install --save" or "add", note = "add a package" })
  ven.pick(tool[1] .. (dir == "" and "" or " in " .. dir), items, function(item)
    ven.ask(tool[1], function(line)
      local command = { tool[1], output = "show" }
      if dir ~= "" then
        add(command, tool[3])
        add(command, dir)
      end
      local given = words(line)
      if #given == 0 then return end
      for _, w in ipairs(given) do add(command, w) end
      ven.run(command, function(done)
        ven.say(tool[1] .. " " .. trim(line) .. (done.code == 0 and " is done" or " ended with an error"), done.code == 0 and "good" or "bad")
      end)
    end, item.title .. (item.title:match("^run ") and "" or item.title == "install" and "" or " "))
  end)
end

-- Tests ------------------------------------------------------------------------

function js.code_and_tests(file)
  local dir, name, ending = file.path:match("^(.-)([^/]+)%.([cm]?[jt]sx?)$")
  if not name then return ven.say("Save this file first", "bad") end
  local code = name:match("^(.*)%.test$") or name:match("^(.*)%.spec$")
  local found, seen = {}, {}
  local function look(pattern)
    for _, path in ipairs(ven.find(pattern)) do
      if not seen[path] and path ~= file.path and path:match("%.[cm]?[jt]sx?$") or path:match("%.vue$") then
        if not seen[path] then add(found, path) end
        seen[path] = true
      end
    end
  end
  if code then look("**/" .. code .. ".*") else
    look("**/" .. name .. ".test.*")
    look("**/" .. name .. ".spec.*")
  end
  -- The one that shares most of its path is meant most likely.
  local function near(path)
    local n = 0
    while n < #path and path:byte(n + 1) == file.path:byte(n + 1) do n = n + 1 end
    return n
  end
  local kept = {}
  for _, path in ipairs(found) do
    local last = path:match("([^/]+)%.[^%.]+$")
    if not code or last == code then add(kept, path) end
  end
  table.sort(kept, function(a, b) local x, y = near(a), near(b) if x ~= y then return x > y end return a < b end)
  if kept[1] then return ven.open(kept[1]) end
  if code then return ven.say("There is no " .. code .. " that this file tests", "bad") end
  local path = dir .. name .. ".test." .. ending
  local vitest = ven.exists(bin .. "vitest")
  local text = (vitest and "import { describe, expect, it } from 'vitest'\n" or "") .. "import {  } from './" .. name .. "'\n\ndescribe('" .. name .. "', () => {\n  it('', () => {\n  })\n})\n"
  ven.create(path, text)
  ven.say(path .. " is new, and not saved yet")
end

return js
