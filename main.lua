-- Hot air and particles over the score's flames, as a Steamodded screen shader.
--
-- The files:
--   main.lua                  the air, the particles, the fire's hook, the number test, settings
--   config.lua                the settings' defaults
--   assets/shaders/haze.fs    bends the finished picture over the flames
--   localization/             the settings' names, the mod's description in Bulgarian

local config = SMODS.current_mod.config

-------------------------------------------------------------------------------
-- Data
-------------------------------------------------------------------------------

FEEL_THE_HEAT = {
    -- NOTE: Limits per frame; above them the air flickers instead of rising. step = of the fire's
    -- timer at game speed 1, most = of a layer, in noise cells. "No speed limit" skips both.
    step = 0.05, most = 0.63,
    spark = 6, -- limit of the particles, per second
    wild = 10, -- wave width per 1 of over
}
local H = FEEL_THE_HEAT
local PIXEL = 2.5 / 60 -- a pixel of the flames, in game units

-- NOTE: burn = the fire's real_intensity, hot = strength of the air, high = its height,
-- over = log10 above intensity 10, seen = the fire's timer in the last frame.
local burn, hot, high, over, seen = 0, 0, 0, 0, nil
-- NOTE: times = log10(score / blind), lead = its share of over, wish = intensity by the blind,
-- blaze = the intensity the air uses, alive = 1 while the fire is fed, down to 0 as it goes out.
local times, lead, wish, blaze, alive = 0, 0, 0, 0, 0

-- NOTE: {speed, period} of the shader's three noise layers and of the sway. risen = their offsets.
local LAYERS, risen = {{2.1, 16}, {3.4, 16}, {6.3, 16}, {0.9, 2 * math.pi}}, {0, 0, 0, 0}

-------------------------------------------------------------------------------
-- Air
-------------------------------------------------------------------------------

-- NOTE: The burning flames, sorted by x.
local function flames()
    local out = {}
    for _, v in pairs(G.ARGS.flame_handler or {}) do
        local e, fire = G.HUD and G.HUD:get_UIE_by_ID(v.id), G.ARGS[v.arg_tab]
        local o = e and e.config.object
        if fire and o and o.VT.w > 0.1 then out[#out + 1] = {x = o.VT.x + o.VT.w / 2, y = o.VT.y + o.VT.h * 0.6, w = o.VT.w, fire = fire} end
    end
    table.sort(out, function(a, b) return a.x < b.x end)
    return out
end

-- NOTE: Noise with a period of 16 cells. Returns the value and its x and y derivatives.
local grain = {}
do
    local rnd = love.math.newRandomGenerator(7)
    for i = 0, 255 do grain[i] = rnd:random() end
end
local function noise(x, y)
    local i, j = math.floor(x), math.floor(y)
    local u, v = x - i, y - j
    local a, b = grain[j % 16 * 16 + i % 16], grain[j % 16 * 16 + (i + 1) % 16]
    local c, d = grain[(j + 1) % 16 * 16 + i % 16], grain[(j + 1) % 16 * 16 + (i + 1) % 16]
    local su, sv = u * u * (3 - 2 * u), v * v * (3 - 2 * v)
    local top, low = a + (b - a) * su, c + (d - c) * su
    return top + (low - top) * sv, 6 * u * (1 - u) * ((b - a) * (1 - sv) + (d - c) * sv), 6 * v * (1 - v) * (low - top)
end

-- NOTE: The same noise as the shader's texture, 8 pixels per cell: r = value, g, b = derivatives.
local function threads()
    local data = love.image.newImageData(128, 128)
    data:mapPixel(function(x, y)
        local n, right, down = noise(x / 8, y / 8)
        return n, 0.5 + right / 4, 0.5 + down / 4, 1
    end)
    local image = love.graphics.newImage(data)
    image:setFilter('linear', 'linear')
    image:setWrap('repeat', 'repeat')
    return image
end

-------------------------------------------------------------------------------
-- Particles
-------------------------------------------------------------------------------

-- NOTE: most = how many at once, rate = base, per intensity, per over; v, life = base, random part
-- (life: per over, too); w = min and max size in flame pixels; push, flutter = sideways movement;
-- behind = the share drawn under the shader.
local TIP = {1, 1, 0.88} -- colour at the start
local SPARK = {most = 110, rate = {4, 1.6, 14}, v = {1.3, 1.5}, w = {1, 1}, life = {0.9, 1.3, 0.5}, push = 2.6, flutter = 0, spin = 0, behind = 0, shrink = 0.6, due = 0}
local ASH = {most = 60, rate = {2.8, 1.1, 8}, v = {0.75, 0.85}, w = {1, 2}, life = {1.5, 1.7, 0.6}, push = 2.8, flutter = 0.45, spin = 3.5, behind = 0.6, shrink = 0.35, due = 0}
local KINDS = {{}, {SPARK}, {ASH}, {SPARK, ASH}}
local sparks = {}
local function fly(all, rise)
    local kinds, rnd = KINDS[config.particles], math.random
    SPARK.n, ASH.n = 0, 0
    for _, s in ipairs(sparks) do s.kind.n = s.kind.n + 1 end
    for _, kind in ipairs(kinds) do
        local rate = alive * (kind.rate[1] + kind.rate[2] * math.min(blaze, 10) + kind.rate[3] * over)
        kind.due = burn > 0.1 and all[1] and kind.due + rise * rate * (kinds[2] and 0.65 or 1) or 0
        while kind.due >= 1 do
            kind.due = kind.due - 1
            local from, w = all[rnd(#all)], rnd(kind.w[1], kind.w[2])
            if kind.n < kind.most then
                kind.n = kind.n + 1
                sparks[#sparks + 1] = {
                    kind = kind, x = from.x + (rnd() - 0.5) * 0.7 * from.w, y = from.y, up = (0.25 + 0.07 * math.min(burn, 10)) * (0.8 + 0.4 * rnd()), v = kind.v[1] + kind.v[2] * rnd(),
                    w = w, h = kind.spin > 0 and math.max(2, w - 1) or w, turn = 6 * rnd(), spin = kind.spin * (1 + rnd()), behind = rnd() < kind.behind,
                    age = 0, life = kind.life[1] + kind.life[2] * rnd() + kind.life[3] * over,
                }
            end
        end
    end
    for i = #sparks, 1, -1 do
        local s = sparks[i]
        s.age, s.up, s.turn = s.age + rise, s.up + s.v * rise, s.turn + s.spin * rise
        -- NOTE: The shader's slow layer, so the particles move with the air.
        local push = noise((s.x + G.ROOM.T.x) * 0.7, (s.y - s.up + G.ROOM.T.y) * 0.6 + risen[1]) - 0.5
        s.x = s.x + (push * (s.kind.push + 3 * over) + s.kind.flutter * math.sin(s.turn * 0.7)) * rise
        if s.age > s.life then table.remove(sparks, i) end
    end
end

local function draw_sparks(unit, behind)
    love.graphics.push()
    love.graphics.scale(unit)
    for _, s in ipairs(sparks) do
        if s.behind == behind then
            local t, tumbles = s.age / s.life, s.kind.spin > 0
            local size = 1 - s.kind.shrink * t
            local w = math.max(1, math.ceil(s.w * size * (tumbles and 0.4 + 0.6 * math.abs(math.cos(s.turn)) or 1))) * PIXEL
            local h = math.max(1, math.ceil(s.h * size * (tumbles and 0.5 + 0.5 * math.abs(math.sin(s.turn * 0.7)) or 1))) * PIXEL
            local x = math.floor((s.x + 0.05 * s.up * math.sin(risen[4] + s.up * 0.55) + G.ROOM.T.x - w / 2) / PIXEL + 0.5) * PIXEL
            local y = math.floor((s.y - s.up + G.ROOM.T.y - h / 2) / PIXEL + 0.5) * PIXEL
            local alpha = math.min(1, 2.5 * (1 - t)) * math.min(1, hot / 0.3)
            local cool, grey, c = math.min(1, t / 0.35), 0.95 - 0.35 * t, {}
            for i = 1, 3 do c[i] = TIP[i] + (grey - TIP[i]) * cool end
            love.graphics.setColor(0, 0, 0, 0.45 * alpha) -- shadow
            love.graphics.rectangle('fill', x, y + PIXEL, w, h)
            love.graphics.setColor(c[1], c[2], c[3], alpha)
            love.graphics.rectangle('fill', x, y, w, h)
        end
    end
    love.graphics.pop()
    love.graphics.setColor(1, 1, 1, 1)
end

-------------------------------------------------------------------------------
-- Shader
-------------------------------------------------------------------------------

SMODS.ScreenShader({
    key = 'haze', path = 'haze.fs', order = -10,
    should_apply = function(self)
        local real, speed, all = math.min(G.real_dt, 0.05), G.SPEEDFACTOR, flames()
        local dt = real * speed
        local fire = all[1] and all[1].fire
        burn = fire and fire.real_intensity or 0
        blaze = config.measure == 3 and burn > 0.1 and fire.intensity > 0 and math.max(burn, wish) or burn
        -- NOTE: Without a score the fire fades for seconds. Below intensity 1 there is hardly a flame
        -- left, so the air and the particles end there.
        alive = burn > 0.1 and (fire.intensity > 0 and 1 or math.min(1, math.max(0, (burn - 1) / 3))) or 0
        local to = alive * (0.35 + 0.09 * math.min(blaze, 10))
        if G.SETTINGS.reduced_motion or G.OVERLAY_MENU or G.STAGE ~= G.STAGES.RUN or config.intensity == 0 and config.particles == 1 then to, hot, sparks = 0, 0, {} end
        hot = hot + (to - hot) * math.min(1, dt * 2.5)
        if hot < 0.02 then seen, sparks = nil, {} return false end
        -- NOTE: The game's flames stop growing at intensity 10, the air does not.
        lead = lead + (math.min(1.6, math.max(0, 0.8 * (times - 1))) - lead) * math.min(1, dt * 2.5)
        over = math.max(math.log10(math.max(blaze, 10) / 10), lead)
        high = 2.5 + 4.5 * math.min(hot, 1.25) + 2.5 * over
        local fast = seen and fire and fire.timer - seen or 0
        -- NOTE: The fire's timer follows the game speed only with measure = 2 (flame_handler below).
        if config.measure ~= 2 then fast = fast * speed end
        fast = math.max(fast, config.measure == 3 and dt * (1 + 0.2 * blaze) or dt)
        seen = fire and fire.timer
        for i, layer in ipairs(LAYERS) do
            local by = layer[1] * fast
            if not config.unbound then by = math.min(by, layer[1] * H.step * speed, H.most) end
            risen[i] = (risen[i] + by) % layer[2]
        end
        if fire then
            local a, b = all[1], all[#all]
            self.at = {(a.x + b.x) / 2, a.y, (b.x - a.x) / 2 + a.w * 0.4}
        end
        fly(all, math.min(fast, H.step * speed, H.spark * real))
        return self.at
    end,
    send_vars = function(self)
        H.map = H.map or threads()
        self.unit = G.TILESCALE * G.TILESIZE * G.CANV_SCALE
        return {
            size = {G.CANVAS:getWidth() / self.unit, G.CANVAS:getHeight() / self.unit},
            heat = {self.at[1] + G.ROOM.T.x, self.at[2] + G.ROOM.T.y, self.at[3], hot * config.intensity / 50}, high = high, wild = H.wild * over,
            risen = risen,
            block = config.look == 2 and PIXEL or 0, threads = H.map,
        }
    end,
    -- NOTE: The shader runs only on the scissored column over the flames.
    draw = function(self, shader, canvas)
        local u, x, y, wide = self.unit, self.at[1] + G.ROOM.T.x, self.at[2] + G.ROOM.T.y, 1.1 * (self.at[3] + 0.14 * high) + 0.05 * high
        love.graphics.setShader()
        if config.particles > 2 then
            local to = love.graphics.getCanvas()
            love.graphics.setCanvas(canvas)
            draw_sparks(u, true)
            love.graphics.setCanvas(to)
        end
        love.graphics.setBlendMode('replace', 'premultiplied')
        love.graphics.draw(canvas, 0, 0)
        love.graphics.setScissor((x - wide) * u, (y - high) * u, 2 * wide * u, (high + 0.3) * u)
        love.graphics.setShader(shader)
        love.graphics.draw(canvas, 0, 0)
        love.graphics.setScissor()
        love.graphics.setShader()
        love.graphics.setBlendMode('alpha')
        draw_sparks(u, false)
    end,
})

-------------------------------------------------------------------------------
-- Fire
-------------------------------------------------------------------------------

-- NOTE: A number of Amulet or Talisman as a plain one.
local function plain(n) return type(n) == 'number' and n or to_number and to_number(n) or 0 end

-- NOTE: score_intensity is changed only while the game's function runs. measure: 1 = by the score,
-- 2 = by score / blind, unless the score gives more, 3 = the same for the air only. The number test
-- replaces the score.
local flame_handler = G.FUNCS.flame_handler
G.FUNCS.flame_handler = function(e)
    local score = G.ARGS.score_intensity
    if not score then return flame_handler(e) end
    local earned, required = score.earned_score, score.required_score
    local need = config.test and G.GAME.blind and G.GAME.blind.chips or required
    if config.test then
        score.earned_score = to_big and to_big(config.number) or math.min(tonumber(config.number) or 0, 1e308)
        score.required_score = 1
    end
    times, wish = 0, 0
    if config.measure > 1 and plain(need) > 0 and score.earned_score >= need then
        times = math.min(300, math.log10(math.max(1, plain(score.earned_score / need))))
        wish = 3 + 7 * math.min(1, times) + 1.5 * math.min(3, math.max(0, times - 1))
    end
    local real_dt = G.real_dt
    if config.measure == 2 then
        if wish > 0 and plain(score.earned_score) < 5 ^ (wish + 2) then score.earned_score, score.required_score = 5 ^ (wish + 2), 1 end
        -- IMPORTANT: The game's fire uses real_dt, which ignores the game speed. Its formula is
        -- unstable with steps above 0.1.
        G.real_dt = math.min(real_dt * G.SPEEDFACTOR, math.max(real_dt, 0.1))
    end
    flame_handler(e)
    G.real_dt = real_dt
    score.earned_score, score.required_score = earned, required
end

-------------------------------------------------------------------------------
-- Number test
-------------------------------------------------------------------------------

-- NOTE: A button beside the deck shows the values and opens the settings.
local test = {fire = '', air = ''}

local update = Game.update
function Game:update(dt)
    update(self, dt)
    test.fire = localize('feeltheheat_fire') .. (' %.1f'):format(burn) .. (times > 0 and ', X' .. number_format(math.floor(10 ^ times + 0.5)) or '')
    test.air = localize('feeltheheat_air') .. (' %d%%'):format(hot * config.intensity * (1 + over) + 0.5)
    local wanted = config.test and G.STAGE == G.STAGES.RUN and G.deck
    if test.button and (not wanted or test.button.REMOVED or test.deck ~= G.deck) then
        if not test.button.REMOVED then test.button:remove() end
        test.button = nil
    end
    if wanted and not test.button then
        local function line(ref, key, scale) return {n = G.UIT.R, config = {align = 'cm'}, nodes = {{n = G.UIT.T, config = {ref_table = ref, ref_value = key, scale = scale, colour = G.C.UI.TEXT_LIGHT, shadow = true}}}} end
        test.deck = G.deck
        test.button = UIBox({
            definition = {n = G.UIT.ROOT, config = {align = 'cm', colour = G.C.CLEAR}, nodes = {
                {n = G.UIT.C, config = {align = 'cm', padding = 0.08, r = 0.1, minw = 2.6, colour = G.C.ORANGE, button = 'feeltheheat_open', hover = true, shadow = true}, nodes = {
                    line(config, 'number', 0.55), line(test, 'fire', 0.36), line(test, 'air', 0.36),
                }},
            }},
            config = {major = G.deck, align = G.F_PORTRAIT and 'cr' or 'tm', offset = {x = G.F_PORTRAIT and 0.3 or 0, y = G.F_PORTRAIT and 0 or -0.3}, bond = 'Weak'},
        })
    end
end

G.FUNCS.feeltheheat_key = function(e)
    local n, k = config.number, e.config.ref_value
    if k == '<' then n = n:sub(1, -2)
    elseif #n < 9 and not (k == 'e' and (n == '' or n:find('e'))) then n = n .. k end
    config.number = n
end

-------------------------------------------------------------------------------
-- Settings
-------------------------------------------------------------------------------

for _, k in ipairs({'look', 'measure', 'particles'}) do G.FUNCS['feeltheheat_' .. k] = function(e) config[k] = e.to_key end end
G.FUNCS.feeltheheat_open = function()
    G.SETTINGS.paused = true
    G.FUNCS.overlay_menu({definition = create_UIBox_generic_options({back_func = 'feeltheheat_close', contents = H.settings()})})
end
G.FUNCS.feeltheheat_close = function()
    SMODS.save_mod_config(SMODS.Mods.FeelTheHeat)
    G.FUNCS.exit_overlay_menu()
end

function H.settings()
    local function text(k) return localize('feeltheheat_' .. k) end
    local function row(node, padding) return {n = G.UIT.R, config = {align = 'cm', padding = padding or 0.05}, nodes = {node}} end
    local function cycle(k) return row(create_option_cycle({label = text(k), w = 3.6, scale = 0.75, options = text(k .. '_options'), current_option = config[k], opt_callback = 'feeltheheat_' .. k, colour = G.C.RED})) end
    local function toggle(k) return row(create_toggle({label = text(k), w = 3.2, scale = 0.8, label_scale = 0.38, ref_table = config, ref_value = k}), 0) end
    local pad = {row({n = G.UIT.C, config = {align = 'cm', minw = 2.9, minh = 0.7, r = 0.1, colour = G.C.L_BLACK}, nodes = {{n = G.UIT.T, config = {ref_table = config, ref_value = 'number', scale = 0.5, colour = G.C.UI.TEXT_LIGHT}}}})}
    for _, keys in ipairs({'789', '456', '123', 'e0<'}) do
        local nodes = {}
        for k in keys:gmatch('.') do
            nodes[#nodes + 1] = {n = G.UIT.C, config = {align = 'cm', padding = 0.04}, nodes = {{n = G.UIT.C, config = {align = 'cm', minw = 0.9, minh = 0.75, r = 0.1, colour = k == '<' and G.C.RED or G.C.BLUE, button = 'feeltheheat_key', ref_value = k, hover = true, shadow = true}, nodes = {{n = G.UIT.T, config = {text = k, scale = 0.45, colour = G.C.UI.TEXT_LIGHT}}}}}}
        end
        pad[#pad + 1] = {n = G.UIT.R, config = {align = 'cm'}, nodes = nodes}
    end
    return {
        {n = G.UIT.C, config = {align = 'cm', padding = 0.05}, nodes = {
            row(create_slider({label = text('intensity'), w = 3.2, h = 0.4, label_scale = 0.38, ref_table = config, ref_value = 'intensity', min = 0, max = 100})),
            cycle('look'), cycle('particles'), cycle('measure'),
            toggle('unbound'), toggle('test'),
        }},
        {n = G.UIT.C, config = {align = 'cm', padding = 0.05}, nodes = pad},
    }
end

SMODS.current_mod.config_tab = function()
    return {n = G.UIT.ROOT, config = {align = 'cm', padding = 0.15, r = 0.1, colour = G.C.BLACK}, nodes = H.settings()}
end
