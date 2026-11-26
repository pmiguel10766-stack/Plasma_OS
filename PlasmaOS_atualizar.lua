-- Plasma OS - Atualizador
-- Chamado pelo app Ajustes (botão Instalar), com o contexto do sistema como primeiro argumento.
-- Baixa files.txt e cada arquivo listado. Confere tudo antes de gravar qualquer coisa.
-- Antes de sobrescrever, guarda cópias de init.lua e boot.lua em /PlasmaOS/backup/.
-- Não mexe em dados do usuário (usuario.cfg, notas, fotos, lixeira, scripts).
-- Depois de atualizar, reinicie o Plasma para aplicar.

local ctx = ...

local REPO    = "https://raw.githubusercontent.com/pmiguel10766-stack/Plasma_OS/refs/heads/main/"
local TIMEOUT = 20
local BACKUP  = "/PlasmaOS/backup/"

-- Arquivos que nunca são sobrescritos, mesmo se aparecerem na lista
local PROTECTED = {
  ["PlasmaOS/usuario.cfg"] = true,
  ["PlasmaOS/notas.txt"]   = true,
}

if not ctx or not ctx.fs then
  error("Atualizador: contexto do sistema indisponível.")
end

local function getInternet()
  local addr = component.list("internet")()
  if not addr then error("Sem placa de rede (internet card).") end
  return component.proxy(addr)
end

-- Baixa um arquivo inteiro. Lança erro se não conseguir.
local function httpGet(inet, url)
  local okReq, h, err = pcall(inet.request, url)
  if not okReq then error("requisição recusada: " .. tostring(h)) end
  if not h then error("não foi possível abrir: " .. tostring(err)) end
  local deadline = computer.uptime() + TIMEOUT
  while not h.finishConnect() do
    if computer.uptime() > deadline then
      h.close()
      error("tempo esgotado: " .. url)
    end
    computer.pullSignal(0.1)
  end
  local parts = {}
  while true do
    local chunk, reason = h.read(math.huge)
    if chunk then
      parts[#parts + 1] = chunk
    else
      h.close()
      if reason then error("erro de leitura: " .. tostring(reason)) end
      return table.concat(parts)
    end
  end
end

local function readFile(path)
  if not ctx.fs.exists(path) then return nil end
  local h = ctx.fs.open(path, "r")
  if not h then return nil end
  local parts = {}
  repeat
    local chunk = ctx.fs.read(h, math.huge)
    if chunk then parts[#parts + 1] = chunk end
  until not chunk
  ctx.fs.close(h)
  return table.concat(parts)
end

local function writeFile(path, data)
  local dir = path:match("^(.*)/[^/]*$")
  if dir and dir ~= "" and not ctx.fs.exists(dir) then
    ctx.fs.makeDirectory(dir)
  end
  local h, err = ctx.fs.open(path, "w")
  if not h then error("não foi possível gravar " .. path .. ": " .. tostring(err)) end
  local ok, werr = ctx.fs.write(h, data)
  ctx.fs.close(h)
  if not ok then error("erro ao gravar " .. path .. ": " .. tostring(werr)) end
end

-- 1) lista de arquivos
local inet = getInternet()
local list = httpGet(inet, REPO .. "files.txt")

local paths = {}
for line in list:gmatch("[^\r\n]+") do
  line = line:match("^%s*(.-)%s*$")
  if line ~= "" and line:sub(1, 1) ~= "#" and not PROTECTED[line] then
    paths[#paths + 1] = line
  end
end
if #paths == 0 then error("files.txt vazio.") end

-- 2) baixa tudo e confere antes de tocar no disco
local files = {}
for i, p in ipairs(paths) do
  local body = httpGet(inet, REPO .. p)
  if body == "" then error("arquivo vazio: " .. p) end
  if p:sub(-4) == ".lua" then
    local fn, serr = load(body, "=" .. p, "t")
    if not fn then error("erro de sintaxe em " .. p .. ": " .. tostring(serr)) end
  end
  files[i] = { path = p, data = body }
end

-- 3) cópia de segurança do que vai ser trocado
for _, f in ipairs({ "init.lua", "PlasmaOS/boot.lua" }) do
  local old = readFile("/" .. f)
  if old then
    local name = f:gsub("/", "_")
    writeFile(BACKUP .. name, old)
  end
end

-- 4) grava
local count = 0
for _, f in ipairs(files) do
  writeFile("/" .. f.path, f.data)
  count = count + 1
end

if ctx.notify then ctx.notify(count .. " arquivos atualizados.", 6) end
